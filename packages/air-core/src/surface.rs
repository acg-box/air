//! The host owns the window and input method. Native Shell owns the virtual
//! result list. A row carries only display text and a generation-scoped index.
use std::{
	ffi::{CStr, c_char, c_void},
	ptr,
	rc::Rc,
	time::Duration,
};

use nsh_base::{ScrollbarLook, ScrollbarMode, ScrollbarTheme};
use nsh_core::{
	element::{StyleRefinement, desktop, desktop::MenuItem},
	prelude::{
		self, AdaptiveColor, AnimatedNode, AnimatedValue, ComponentBuilder as _, ContextMenuEvent,
		Easing, Element as _, FluentBuilder as _, Interactive as _, IntoElement, ListLayout as _,
		MouseEvent, ParentElement as _, Point, PointerEvents, Points, Rgba, Signal, Spawned,
		Stored, Styled as _, Text, component,
	},
};
use nsh_platform_macos::{
	App, AppOptions, AppView, Appearance, NativeComponent, Root,
	objc2::{MainThreadMarker, rc::Retained},
	objc2_app_kit::NSView,
};
use serde::Deserialize;
use serde_json::Value;

type Action = extern "C" fn(u64, u32, bool);

type Hover = extern "C" fn(u64, u32, u64);

type Image = extern "C" fn(*mut c_void, u64, u32);

const ROW_HEIGHT: f32 = 36.;
// Extend the button through the visual padding, exactly to the row's edges.
const ROW_INSETS: prelude::EdgeInsets = prelude::EdgeInsets {
	top: prelude::px(1.),
	right: prelude::px(6.),
	bottom: prelude::px(1.),
	left: prelude::px(6.),
};
const HOVER_DELAY: Duration = Duration::from_millis(55);

struct Icon(Retained<NSView>, Image);
impl NativeComponent for Icon {
	fn view(&self) -> Retained<NSView> {
		self.0.clone()
	}

	fn set_prop(&mut self, name: &str, data: Option<&Value>) {
		if name == "item"
			&& let Some((version, row)) = data.and_then(row_id)
		{
			(self.1)(ptr::from_ref(&*self.0).cast_mut().cast(), version, row);
		}
	}
}

#[derive(PartialEq, Deserialize)]
struct Row {
	title: String,
	detail: String,
	badge: String,
	key: String,
	enabled: bool,
	#[serde(default)]
	calculation: bool,
	#[serde(rename = "revealTitle")]
	reveal_title: Option<String>,
}

#[derive(PartialEq, Deserialize)]
struct Palette {
	foreground: u32,
	accent: u32,
}

#[derive(PartialEq, Deserialize)]
struct Frame {
	generation: u64,
	dark: bool,
	contrast: bool,
	#[serde(default, rename = "alwaysShowScroller")]
	always_show_scroller: bool,
	#[serde(default)]
	overflow: bool,
	palette: Option<Palette>,
	selected: usize,
	top: Option<usize>,
	rows: Option<Vec<Row>>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct RowColors {
	ink: Rgba,
	muted: Rgba,
	highlight: Rgba,
	pressed: Rgba,
}
impl RowColors {
	fn new(dark: bool, contrast: bool, palette: Option<Palette>) -> Self {
		if let Some(palette) = palette.filter(|_| !contrast) {
			let ink = prelude::rgb(palette.foreground);
			let accent = prelude::rgb(palette.accent);

			return Self {
				ink,
				muted: ink.alpha(0.85),
				highlight: accent.alpha(0.20),
				pressed: accent.alpha(0.26),
			};
		}

		let ink = prelude::rgb(if dark { 0xfafafa } else { 0x141414 });
		let muted =
			if contrast { ink } else { prelude::rgb(if dark { 0xc8c8c8 } else { 0x484848 }) };

		Self {
			ink,
			muted,
			highlight: ink.alpha(if contrast { 0.24 } else { 0.11 }),
			pressed: ink.alpha(if contrast { 0.3 } else { 0.17 }),
		}
	}
}

#[derive(Default)]
struct Pointer {
	position: Option<Point<Points>>,
	row: Option<usize>,
	delay: Option<Spawned<()>>,
	revision: u64,
}
impl Pointer {
	fn enter(&mut self, event: &MouseEvent, index: usize) -> bool {
		// Modifier keys can repeat a move after the keyboard scrolls rows under the mouse.
		if self.position.replace(event.page_position) == Some(event.page_position)
			|| event.pressed_button.is_some()
			|| self.row == Some(index)
		{
			return false;
		}

		self.cancel();

		self.row = Some(index);

		true
	}

	fn cancel(&mut self) {
		self.row = None;

		if let Some(delay) = self.delay.take() {
			delay.cancel();
		}
	}
}

// Keep the native animation nodes across list updates. Only the label moves,
// so a press always targets the current row and its full hit area.
#[derive(Clone, Copy)]
struct TextMotion {
	progress: AnimatedValue,
	opacity: AnimatedNode,
	offset: AnimatedNode,
}
impl TextMotion {
	fn new() -> Self {
		let progress = prelude::animated_value(1.);

		Self {
			progress,
			opacity: progress.interpolate(&[0., 1.], &[0.6, 1.]),
			offset: progress.interpolate(&[0., 1.], &[3., 0.]),
		}
	}

	fn bind(self, label: Text) -> Text {
		label
			.pointer_events(PointerEvents::None)
			.bind_opacity(&self.opacity)
			.bind_translate_y(&self.offset)
	}

	fn reveal(self, start: f32, ms: f32) {
		self.progress.set(start);

		drop(self.progress.timing(1., ms, Easing::EaseOut));
	}
}

#[derive(Clone, Copy)]
struct CalculationMotion {
	title: TextMotion,
	detail: TextMotion,
}
impl CalculationMotion {
	fn reset(self) {
		self.title.progress.set(1.);
		self.detail.progress.set(1.);
	}

	fn update(self, before: &[Row], after: &[Row]) {
		let previous = before.first().filter(|row| row.calculation);
		let Some(row) = after.first().filter(|row| row.calculation) else {
			if previous.is_some() {
				self.reset();
			}

			return;
		};

		if !motion_enabled() {
			return;
		}

		let same_state = previous.filter(|old| old.enabled == row.enabled);
		// Keep successive digits within one point of their final baseline.
		let (start, ms) = if same_state.is_some() {
			(0.7, 78.)
		} else if previous.is_some() && !row.enabled {
			(0.4, 115.)
		} else {
			(0., 100.)
		};

		if same_state.is_none_or(|old| old.title != row.title) {
			self.title.reveal(start, ms);
		}
		if !row.detail.is_empty() && same_state.is_none_or(|old| old.detail != row.detail) {
			self.detail.reveal(start, ms);
		}
	}
}

#[derive(Default, PartialEq)]
struct Results {
	generation: u64,
	rows: Vec<Row>,
	reserve_track: bool,
}
impl Results {
	fn row(
		&self,
		index: usize,
		selected: Signal<usize>,
		pointer: Stored<Pointer>,
		colors: RowColors,
		motion: CalculationMotion,
	) -> Option<impl IntoElement + use<>> {
		let row = self.rows.get(index)?;
		let mut insets = ROW_INSETS;

		if self.reserve_track {
			// Leave a gap between the selection and the persistent thumb.
			insets.right = prelude::px(11.);
		}

		let generation = self.generation;
		let enabled = row.enabled;
		let RowColors { ink, muted, highlight, pressed } = colors;
		let icon = prelude::native("AirImage")
			.prop("item", serde_json::json!([generation, index]))
			.size(prelude::px(24.))
			.pointer_events(PointerEvents::None)
			.flex_shrink_0();
		let secondary =
			|text: &str| (!text.is_empty()).then(|| label(text, 11., muted).flex_shrink_0());
		let mut title = label(&row.title, 13., ink);
		let mut subtitle = secondary(&row.detail);

		if row.calculation {
			if enabled {
				title = title.tabular_nums();
			}

			title = motion.title.bind(title);
			subtitle = subtitle.map(|text| motion.detail.bind(text));
		}

		let detail = prelude::view().flex_1().min_w(prelude::px(0.)).child(title).child(subtitle);
		let content = prelude::view()
			.flex_row()
			.items_center()
			.gap(prelude::px(8.))
			.w_full()
			.h_full()
			.px(prelude::px(8.))
			.child(icon)
			.child(detail)
			.child(secondary(&row.badge))
			.child(secondary(&row.key));
		let spoken = [&row.title, &row.detail, &row.badge, &row.key]
			.into_iter()
			.filter(|s| !s.is_empty())
			.cloned()
			.collect::<Vec<_>>()
			.join(", ");
		let activate = move |reveal: bool| {
			prelude::host_post("air.open", serde_json::json!([generation, index, reveal]))
		};
		let button = nsh_base::button()
			.disabled(!enabled)
			.hit_slop(insets)
			.accessibility_label(spoken)
			.selected(move || selected.get() == index)
			.on_press_down(move || pointer.with(Pointer::cancel))
			.on_press(move || activate(false))
			.rounded(prelude::px(8.))
			.cursor_pointer()
			.bg(move || if selected.get() == index { highlight } else { ink.alpha(0.) })
			.when(motion_enabled(), |button| button.transition_colors().duration(78.).ease_out())
			.active(move |s| s.bg(pressed).transition_none())
			.flex_1()
			.child(content);
		let button = if let Some(title) = row.reveal_title.clone() {
			button.on_context_menu(move |event: &ContextMenuEvent| {
				pointer.with(Pointer::cancel);

				drop(desktop::popup_menu_at(
					vec![
						MenuItem::new(title.clone())
							.shortcut("mod+enter")
							.on_select(move || activate(true)),
					],
					event.page_position,
				));
			})
		} else {
			button
		};

		Some(
			prelude::view()
				.h(prelude::px(ROW_HEIGHT))
				.py(insets.top)
				.pl(insets.left)
				.pr(insets.right)
				.on_mouse_move(move |event: &MouseEvent| {
					pointer.with(|p| {
						if p.enter(event, index) && enabled {
							let revision = p.revision;

							p.delay = Some(prelude::set_timeout(HOVER_DELAY, move || {
								prelude::host_post(
									"air.hover",
									serde_json::json!([generation, index, revision]),
								);
							}));
						}
					});
				})
				.on_mouse_leave(move |_: &MouseEvent| {
					pointer.with(|p| {
						if p.row == Some(index) {
							p.cancel();
						}
					});
				})
				.child(button),
		)
	}
}

struct Surface {
	app: Rc<AppView>,
	dark: Option<bool>,
}

/// Height of one result in AppKit points, including its vertical insets.
#[unsafe(no_mangle)]
pub extern "C" fn air_row_height() -> f64 {
	f64::from(ROW_HEIGHT)
}

/// Create a main-thread surface and return a borrowed AppKit view.
///
/// # Safety
/// The host must supply process-lifetime callbacks and a writable view slot.
/// Keep the surface alive for as long as the window uses the view.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_create(
	event: Action,
	hover: Hover,
	image: Image,
	view: *mut *mut c_void,
) -> *mut c_void {
	let Some(thread) = MainThreadMarker::new() else { return ptr::null_mut() };

	if view.is_null() {
		return ptr::null_mut();
	}

	let app = AppView::new(
		thread,
		AppOptions {
			title: "Air".into(),
			app_id: "box.acg.air".into(),
			transparent: true,
			..AppOptions::default()
		},
	);

	app.register_component(
		"AirImage",
		Rc::new(move |_| Box::new(Icon(NSView::new(thread), image))),
	);

	app.host().handle("air.open", move |request| {
		let value = request.data();

		if let (Some((version, index)), Some(reveal)) = (row_id(value), value[2].as_bool()) {
			event(version, index, reveal);
		}
	});
	app.host().handle("air.hover", move |request| {
		let value = request.data();

		if let (Some((version, index)), Some(revision)) = (row_id(value), value[2].as_u64()) {
			hover(version, index, revision);
		}
	});

	let native = ptr::from_ref(&*app.view()).cast_mut().cast();

	// SAFETY: The host provides a writable pointer and keeps the owner alive.
	unsafe { view.write(native) };

	Box::into_raw(Box::new(Surface { app, dark: None })).cast()
}

/// Update the presentation. Load the engine once the window owns the view.
///
/// # Safety
/// The caller retains the surface and a NUL-terminated UTF-8 buffer for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_display(raw: *mut c_void, state: *const c_char, dark: bool) -> bool {
	if raw.is_null() || state.is_null() || MainThreadMarker::new().is_none() {
		return false;
	}

	// SAFETY: Both arguments are main-thread borrows with no concurrent access.
	let (surface, data) = unsafe { (&mut *raw.cast::<Surface>(), CStr::from_ptr(state)) };
	let Ok(text) = data.to_str() else { return false };
	let start = surface.dark.is_none();

	if surface.dark != Some(dark) {
		surface.dark = Some(dark);

		surface.app.set_appearance(if dark { Appearance::Dark } else { Appearance::Light });
	}
	if start {
		surface.app.load(App::Rust(launcher_root()));
	}

	surface.app.host().send("air.display", Value::String(text.to_owned())).is_ok()
}

/// Give the keyboard priority over an earlier pointer move.
///
/// # Safety
/// The caller must retain the surface and call on the main thread.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_cancel_hover(raw: *mut c_void, revision: u64) {
	if !raw.is_null() && MainThreadMarker::new().is_some() {
		// SAFETY: The host keeps the main-thread surface alive for this call.
		let surface = unsafe { &*raw.cast::<Surface>() };
		let _ = surface.app.host().send("air.cancelHover", Value::from(revision));
	}
}

/// Stop the list and release its window owner.
///
/// # Safety
/// The host must detach the view, then pass its unique surface once on the main thread.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_destroy(raw: *mut c_void) {
	if !raw.is_null() && MainThreadMarker::new().is_some() {
		// SAFETY: This is the sole owner returned by air_create.
		let surface = unsafe { Box::from_raw(raw.cast::<Surface>()) };

		surface.app.stop();
	}
}

fn motion_enabled() -> bool {
	!prelude::reduce_motion() && !prelude::screen_reader()
}

fn row_id(value: &Value) -> Option<(u64, u32)> {
	Some((value[0].as_u64()?, value[1].as_u64()?.try_into().ok()?))
}

fn launcher_root() -> Root {
	Root::of::<Launcher>().capabilities_json(r#"{"host":["air.open","air.hover"]}"#)
}

fn scrollbar_theme(always: bool, contrast: bool) -> ScrollbarTheme {
	let color = AdaptiveColor::rgb(0x000000, 0xffffff).opacity(if contrast { 0.60 } else { 0.36 });
	let mut look = ScrollbarLook::default();

	// A 4pt thumb inside a 10pt drag area. Shortcuts stay clear of the track.
	look.style = StyleRefinement::default()
		.absolute()
		.top_0()
		.right_0()
		.bottom_0()
		.w(prelude::px(10.))
		.p(prelude::px(3.))
		.into();
	look.thumb_style =
		StyleRefinement::default().w_full().rounded(prelude::px(2.)).bg(color).into();

	let mut theme = ScrollbarTheme::default();

	theme.vertical = Some(look);
	theme.mode = if always { ScrollbarMode::Always } else { ScrollbarMode::Scrolling };
	theme.min_thumb_length = prelude::px(24.);
	theme.motion.idle = 650.;
	theme.motion.exit = 160.;

	theme
}

fn label(text: &str, size: f32, ink: Rgba) -> Text {
	prelude::text(text.to_owned())
		.text_size(prelude::px(size))
		.line_height(prelude::px(size + 3.))
		.text_color(ink)
		.truncate()
}

#[component]
fn Launcher() -> impl IntoElement {
	let data = prelude::signal(Results::default());
	let appearance = prelude::signal(RowColors::new(false, false, None));
	let selected = prelude::signal(0_usize);
	let pointer = prelude::stored(Pointer::default());
	let scroll = prelude::element_ref();
	let scroller = prelude::signal((false, false));
	let motion = CalculationMotion { title: TextMotion::new(), detail: TextMotion::new() };

	prelude::effect(move || {
		if !motion_enabled() {
			motion.reset();
		}
	});

	prelude::effect(move || {
		let (always, contrast) = scroller.get();

		nsh_base::set_scrollbar_theme(Some(scrollbar_theme(always, contrast)));
	});
	prelude::on_host_event("air.cancelHover", move |message| {
		if let Some(revision) = message.as_u64() {
			pointer.with(|p| {
				p.cancel();

				p.revision = revision;
			});
		}
	});
	prelude::on_host_event("air.display", move |message| {
		let Some(payload) = message.as_str() else { return };
		let Ok(frame) = serde_json::from_str::<Frame>(payload) else { return };

		if let Some(rows) = frame.rows {
			pointer.with(Pointer::cancel);
			data.with_untracked(|results| motion.update(&results.rows, &rows));
			data.set(Results {
				generation: frame.generation,
				rows,
				reserve_track: frame.overflow && frame.always_show_scroller,
			});
		}

		scroller.set((frame.always_show_scroller, frame.contrast));
		appearance.set(RowColors::new(frame.dark, frame.contrast, frame.palette));
		selected.set(frame.selected);

		if let Some(top) = frame.top {
			prelude::request_animation_frame(move |_| {
				scroll.scroll_to_index(top as u32, prelude::percentage(0.), prelude::px(0.), false);
			});
		}
	});

	prelude::view().size_full().child(
		prelude::list(
			move || data.with(|results| results.rows.len()),
			move |position| {
				prelude::dynamic(move || {
					data.with(|results| {
						results.row(position.index(), selected, pointer, appearance.get(), motion)
					})
				})
			},
		)
		.element_ref(&scroll)
		.estimated_item_size(prelude::px(ROW_HEIGHT))
		.flex_1(),
	)
}

#[cfg(test)]
mod tests {
	use nsh_core::{
		ApproxTextEngine, Core, EventKind, EventPayload, FontVariant, MountBatch, MountItem,
		PointerEvents, TransitionProps,
		access::Access,
		animation::{AnimationOp, AnimationProp, Driver},
		element::Environment,
		host_channel::HostRequest,
		input,
		platform::{Idiom, Os},
		prelude::{self},
	};
	use serde_json::Value;

	use crate::surface::{Frame, Pointer, ROW_HEIGHT, Row, RowColors};

	fn colors(payload: &Value) -> RowColors {
		let frame = serde_json::from_value::<Frame>(payload.clone()).unwrap();

		RowColors::new(frame.dark, frame.contrast, frame.palette)
	}

	fn result_list(width: f32) -> Core<ApproxTextEngine> {
		let window = prelude::size(prelude::px(width), prelude::px(ROW_HEIGHT * 2.));
		let mut core = Core::new(ApproxTextEngine, window);
		let root = super::launcher_root();

		core.set_environment(Environment {
			window,
			os: Os::MacOs,
			idiom: Idiom::Desktop,
			..Default::default()
		});
		core.set_access(
			Access { declared: root.capabilities_ref().unwrap().clone(), granted: None }.into(),
		);
		core.mount_root(&root);

		core
	}

	fn display(core: &mut Core<ApproxTextEngine>, generation: u64, rows: Value) -> MountBatch {
		let frame = serde_json::json!({
			"generation": generation, "selected": 0, "dark": false, "contrast": false, "rows": rows
		});

		core.host_event("air.display", &Value::String(frame.to_string()));

		core.commit().unwrap_or_default()
	}

	fn calculation(title: &str, enabled: bool) -> Value {
		serde_json::json!([{
			"title": title, "detail": if enabled { "Copy result" } else { "Keep typing" },
			"badge": "", "key": "", "enabled": enabled, "calculation": true
		}])
	}

	fn timings(batch: &MountBatch) -> Vec<f32> {
		batch
			.items
			.iter()
			.filter_map(|item| match item {
				MountItem::Animation(AnimationOp::Start {
					driver: Driver::Timing { duration_ms, .. },
					..
				}) => Some(*duration_ms),
				_ => None,
			})
			.collect()
	}

	#[test]
	fn calculation_motion_keeps_the_current_answer_actionable() {
		let mut core = result_list(380.);

		core.commit();

		let first = display(&mut core, 1, calculation("3", true));

		assert_eq!(timings(&first), [100., 100.]);

		let number = first
			.items
			.iter()
			.find_map(|item| match item {
				MountItem::Text { id, text, .. } if text.text == "3" => {
					assert!(text.spans[0].style.font_variant.has(FontVariant::TABULAR_NUMS));

					Some(*id)
				},
				_ => None,
			})
			.unwrap();

		assert!(first.items.iter().any(|item| matches!(item,
		MountItem::AnimationBindings { id, bindings } if *id == number && matches!(
			bindings.as_slice(), [(AnimationProp::Opacity, _), (AnimationProp::Transform(_), _)]
		))));

		// Updating the number leaves the copy hint still. Tab can produce the same answer.
		let update = display(&mut core, 2, calculation("42", true));

		assert_eq!(timings(&update), [78.]);
		assert!(
			update.items.iter().any(|item| matches!(
				item,
				MountItem::Animation(AnimationOp::Set { value: 0.7, .. })
			))
		);

		let repeated = display(&mut core, 3, calculation("42", true));

		assert!(timings(&repeated).is_empty());

		let button = repeated
			.items
			.iter()
			.find_map(|item| match item {
				MountItem::ViewProps { id, props }
					if props.accessibility.label.as_deref() == Some("42, Copy result") =>
					Some(*id),
				_ => None,
			})
			.unwrap();

		assert!(core.component_event(button, EventKind::Press, &EventPayload::None));

		core.commit();

		let mut requests = Vec::new();

		core.take_host_requests(&mut requests);

		assert!(matches!(requests.as_slice(), [HostRequest::Post { name, args }]
			if name == "air.open" && args == &serde_json::json!([3, 0, false])));

		let hint = display(&mut core, 4, calculation("Complete the expression", false));

		assert_eq!(timings(&hint), [115., 115.]);
		assert!(!core.component_event(button, EventKind::Press, &EventPayload::None));
		assert!(hint.items.iter().any(|item| matches!(item, MountItem::ViewProps { props, .. }
			if props.accessibility.label.as_deref() == Some("Complete the expression, Keep typing")
				&& props.accessibility.state.disabled)));
		assert!(
			timings(&display(&mut core, 5, calculation("Complete the expression", false)))
				.is_empty()
		);
		assert_eq!(timings(&display(&mut core, 6, calculation("42", true))), [100., 100.]);

		let refresh = serde_json::json!({
			"generation": 6, "selected": 0, "top": 0, "dark": true, "contrast": false
		});

		core.host_event("air.display", &Value::String(refresh.to_string()));

		assert!(timings(&core.commit().unwrap()).is_empty());

		let hidden = display(&mut core, 7, serde_json::json!([]));

		assert!(timings(&hidden).is_empty());
		assert!(
			hidden.items.iter().any(|item| matches!(
				item,
				MountItem::Animation(AnimationOp::Set { value: 1., .. })
			))
		);
		assert_eq!(timings(&display(&mut core, 8, calculation("42", true))), [100., 100.]);
	}

	#[test]
	fn accessibility_preferences_stop_motion_and_keep_results_current() {
		for (reduce_motion, screen_reader) in [(true, false), (false, true)] {
			let mut core = result_list(380.);

			core.commit();

			display(&mut core, 1, calculation("3", true));

			core.set_environment(Environment {
				window: prelude::size(prelude::px(380.), prelude::px(ROW_HEIGHT * 2.)),
				os: Os::MacOs,
				idiom: Idiom::Desktop,
				reduce_motion,
				screen_reader,
				..Default::default()
			});

			let stopped = core.commit().unwrap();

			assert!(stopped.items.iter().any(|item| matches!(
				item,
				MountItem::Animation(AnimationOp::Set { value: 1., .. })
			)));

			let answer = display(&mut core, 2, calculation("4", true));

			assert!(timings(&answer).is_empty());
			assert!(answer.items.iter().any(|item| matches!(item,
				MountItem::Text { text, .. } if text.text == "4")));
		}
	}

	#[test]
	fn scrollbar_tracks_overflow_and_passes_clicks_through_when_hidden() {
		let mut core = result_list(380.);

		core.commit();

		let item = serde_json::json!({
			"title": "Clip", "detail": "", "badge": "", "key": "⌘1", "enabled": true
		});
		let mut display = |count, always| {
			let frame = serde_json::json!({
				"generation": 7, "selected": 0, "dark": false, "contrast": false,
				"alwaysShowScroller": always, "overflow": count > 2, "rows": vec![item.clone(); count]
			});

			core.host_event("air.display", &Value::String(frame.to_string()));

			core.commit().unwrap()
		};
		let track = |batch: &MountBatch| {
			batch
				.items
				.iter()
				.find_map(|item| match item {
					MountItem::Frame { id, frame }
						if frame.origin.x == prelude::px(370.)
							&& frame.size.width == prelude::px(10.) =>
						Some(*id),
					_ => None,
				})
				.unwrap()
		};
		let pointer = |batch: &MountBatch, track| {
			batch
				.items
				.iter()
				.rev()
				.find_map(|item| match item {
					MountItem::ViewProps { id, props } if *id == track =>
						Some(props.pointer_events),
					_ => None,
				})
				.unwrap()
		};
		let shown = display(4, true);
		let bar = track(&shown);

		assert_eq!(pointer(&shown, bar), PointerEvents::Auto);
		assert!(shown.items.iter().any(|item| matches!(
			item,
			MountItem::ScrollConfig { replaced: true, scrollbar_visible: false, .. }
		)));
		assert!(shown.items.iter().any(|item| matches!(
			item,
			MountItem::Frame { frame, .. }
				if frame.origin == prelude::point(prelude::px(3.), prelude::px(3.)) && frame.size.width == prelude::px(4.)
		)));
		assert!(shown.items.iter().any(|item| matches!(
			item,
			MountItem::ViewStyle { style, .. } if style.border_radius == prelude::px(2.)
				&& style.background_color == nsh_core::Color::rgba(0, 0, 0, 92)
		)));
		// With the preference unchanged the same track stays mounted.
		assert_eq!(pointer(&display(2, true), bar), PointerEvents::None);
		assert_eq!(pointer(&display(4, true), bar), PointerEvents::Auto);

		let overlay = display(4, false);

		assert_eq!(pointer(&overlay, track(&overlay)), PointerEvents::None);
	}

	#[test]
	fn row_hits_include_padding_and_stop_at_the_next_row() {
		let width = 380.;
		let mut core = result_list(width);
		let payload = serde_json::json!({
			"generation": 7, "selected": 0, "dark": false, "contrast": false,
			"rows": [{"title": "Clip", "detail": "", "badge": "", "key": "", "enabled": true}]
		});

		core.commit();
		core.host_event("air.display", &Value::String(payload.to_string()));

		let batch = core.commit().unwrap();
		let (button, slop) = batch
			.items
			.iter()
			.find_map(|item| match item {
				MountItem::ViewProps { id, props }
					if props.accessibility.label.as_deref() == Some("Clip") =>
					Some((*id, props.hit_slop)),
				_ => None,
			})
			.unwrap();
		let frame = batch
			.items
			.iter()
			.find_map(|item| match item {
				MountItem::Frame { id, frame } if *id == button => Some(*frame),
				_ => None,
			})
			.unwrap();

		assert!(batch.items.iter().any(|item| matches!(item,
			MountItem::ViewStyle { id, style } if *id == button && style.transition
				.is_some_and(|t| t.duration == 78. && t.properties.0 == TransitionProps::COLORS))));
		assert!(timings(&batch).is_empty());

		let hits = |x, y| {
			let local = prelude::point(prelude::px(x), prelude::px(y)) - frame.origin;

			input::hit_area(local, frame.size, slop, None, false, true).in_slop
		};

		for x in [0., 3., 26., 190., width - 0.5] {
			assert!(!hits(x, -0.5));
			assert!(hits(x, 0.));
			assert!(hits(x, ROW_HEIGHT - 0.5));
			assert!(!hits(x, ROW_HEIGHT));
		}

		assert!(!hits(-0.5, 18.));
		assert!(!hits(width, 18.));

		core.set_states(button, nsh_core::tailwind::state::PRESSED);

		assert!(core.commit().unwrap().items.iter().any(|item| matches!(item,
			MountItem::ViewStyle { id, style } if *id == button && style.transition.is_none())));
		assert!(core.component_event(button, EventKind::Press, &EventPayload::None));

		core.commit();

		let mut requests = Vec::new();

		core.take_host_requests(&mut requests);

		assert!(matches!(requests.as_slice(), [HostRequest::Post { name, args }]
			if name == "air.open" && args == &serde_json::json!([7, 0, false])));
	}

	#[test]
	fn only_revealable_rows_receive_a_localized_menu_title() {
		let mut item = serde_json::json!({
			"title": "Résumé", "detail": "", "badge": "", "key": "⌘1", "enabled": true
		});

		assert!(serde_json::from_value::<Row>(item.clone()).unwrap().reveal_title.is_none());

		item["revealTitle"] = serde_json::json!("Im Finder anzeigen");

		let row = serde_json::from_value::<Row>(item).unwrap();

		assert_eq!(row.reveal_title.as_deref(), Some("Im Finder anzeigen"));
		assert_eq!(row.title, "Résumé");
	}

	#[test]
	fn only_pointer_motion_changes_the_keyboard_selection() {
		let mut pointer = Pointer::default();
		let mut event = prelude::MouseEvent::default();

		assert!(pointer.enter(&event, 0));

		pointer.cancel();

		event.position.y = prelude::px(10.);
		event.modifiers.cmd = true;

		assert!(!pointer.enter(&event, 1));

		event.page_position.y = prelude::px(8.);

		assert!(pointer.enter(&event, 1));

		event.pressed_button = Some(prelude::MouseButton::Left);
		event.page_position.y = prelude::px(12.);

		assert!(!pointer.enter(&event, 2));
	}

	#[test]
	fn dwell_restarts_only_when_the_pointer_changes_rows() {
		let mut pointer = Pointer::default();
		let mut event = prelude::MouseEvent::default();

		assert!(pointer.enter(&event, 0));

		event.page_position.y = prelude::px(8.);

		assert!(!pointer.enter(&event, 0));

		event.page_position.y = prelude::px(42.);

		assert!(pointer.enter(&event, 1));

		event.page_position.y = prelude::px(8.);

		assert!(pointer.enter(&event, 0));
		assert_eq!(pointer.row, Some(0));
	}

	#[test]
	fn selection_frames_accept_optional_palettes_and_respect_increased_contrast() {
		let mut frame =
			serde_json::json!({"generation": 1, "selected": 2, "dark": true, "contrast": false});

		assert_eq!(colors(&frame).highlight, prelude::rgb(0xfafafa).alpha(0.11));

		frame["palette"] =
			serde_json::json!({"foreground": 0xf8f8f2, "accent": 0xbd93f9, "background": 0x282a36});

		let themed = colors(&frame);

		assert_eq!(themed.ink, prelude::rgb(0xf8f8f2));
		assert_eq!(themed.muted, themed.ink.alpha(0.85));
		assert_eq!(themed.highlight, prelude::rgb(0xbd93f9).alpha(0.20));
		assert_eq!(themed.pressed, prelude::rgb(0xbd93f9).alpha(0.26));

		frame["contrast"] = serde_json::json!(true);

		for dark in [true, false] {
			frame["dark"] = serde_json::json!(dark);

			let accessible = colors(&frame);

			assert_eq!(accessible, RowColors::new(dark, true, None));
			assert_eq!(accessible.muted, accessible.ink);
		}
	}
}
