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
		self, Accessible as _, AdaptiveColor, AnimatedNode, AnimatedValue, ComponentBuilder as _,
		ContextMenuEvent, Easing, Element as _, ElementRef, Interactive as _, IntoElement,
		ListLayout as _, ListViewport, MouseEvent, ParentElement as _, Point, PointerEvents,
		Points, Rgba, Scrollable as _, Signal, Spawned, Stored, Styled as _, Text, WheelEvent,
		component,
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

type Select = extern "C" fn(u64, u32, u64, bool);

type Image = extern "C" fn(*mut c_void, u64, u32);

const ROW_HEIGHT: f32 = 36.;
// Extend the button through the visual padding, exactly to the row's edges.
const ROW_INSETS: prelude::EdgeInsets = prelude::EdgeInsets {
	top: prelude::px(1.),
	right: prelude::px(6.),
	bottom: prelude::px(1.),
	left: prelude::px(6.),
};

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
	#[serde(default, rename = "hasActions")]
	has_actions: bool,
	selected: usize,
	top: Option<usize>,
	rows: Option<Vec<Row>>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct RowColors {
	ink: Rgba,
	muted: Rgba,
	highlight: Rgba,
}
impl RowColors {
	fn new(dark: bool, contrast: bool, palette: Option<Palette>) -> Self {
		if let Some(palette) = palette.filter(|_| !contrast) {
			let ink = prelude::rgb(palette.foreground);
			let accent = prelude::rgb(palette.accent);

			return Self { ink, muted: ink.alpha(0.85), highlight: accent.alpha(0.20) };
		}

		let ink = prelude::rgb(if dark { 0xfafafa } else { 0x141414 });
		let muted =
			if contrast { ink } else { prelude::rgb(if dark { 0xc8c8c8 } else { 0x484848 }) };

		Self { ink, muted, highlight: ink.alpha(if contrast { 0.24 } else { 0.11 }) }
	}
}

#[derive(Default)]
struct Pointer {
	position: Option<Point<Points>>,
	row: Option<usize>,
	pending: Option<Spawned<()>>,
	has_actions: bool,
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

		if let Some(pending) = self.pending.take() {
			pending.cancel();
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
	fn visible_replacement(&self, selected: usize, top: f32, height: f32) -> Option<usize> {
		if self.rows.is_empty() || height < ROW_HEIGHT {
			return None;
		}

		// Rubber-banding can report an offset beyond either end.
		let top = top.clamp(0., (self.rows.len() as f32 * ROW_HEIGHT - height).max(0.));
		let bottom = top + height;
		let y = selected as f32 * ROW_HEIGHT;

		if y + ROW_HEIGHT > top && y < bottom {
			return None;
		}

		let first = ((top - 0.5) / ROW_HEIGHT).ceil() as usize;
		let end = (((bottom + 0.5) / ROW_HEIGHT).floor() as usize).min(self.rows.len());
		let mut visible = (first..end).filter(|&i| self.rows[i].enabled);

		if y < top { visible.next() } else { visible.next_back() }
	}

	fn insets(&self) -> prelude::EdgeInsets {
		let mut insets = ROW_INSETS;

		if self.reserve_track {
			// Leave a gap between the selection and the persistent thumb.
			insets.right = prelude::px(11.);
		}

		insets
	}

	fn row(
		&self,
		index: usize,
		selected: Signal<usize>,
		pointer: Stored<Pointer>,
		colors: RowColors,
		motion: CalculationMotion,
	) -> Option<impl IntoElement + use<>> {
		let row = self.rows.get(index)?;
		let insets = self.insets();
		let generation = self.generation;
		let enabled = row.enabled;
		let RowColors { ink, muted, .. } = colors;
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
			.active(|s| s.opacity(0.72))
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
							let select = move || {
								prelude::host_post(
									"air.select",
									serde_json::json!([generation, index, revision, false]),
								);
							};

							// Crossing the list to press a footer action must not
							// change its target on the way to the button.
							p.pending = Some(if p.has_actions {
								prelude::set_timeout(Duration::from_millis(55), select)
							} else {
								prelude::request_animation_frame(move |_| select())
							});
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

#[derive(Clone, Copy)]
struct Selection {
	index: Signal<usize>,
	position: AnimatedValue,
	scroll: AnimatedValue,
	follow: AnimatedValue,
	top: Stored<f32>,
	input: Stored<ScrollMode>,
	metrics: Stored<prelude::ScrollEvent>,
}
impl Selection {
	fn new() -> Self {
		Self {
			index: prelude::signal(0),
			position: prelude::animated_value(0.),
			scroll: prelude::animated_value(0.),
			follow: prelude::animated_value(0.),
			top: prelude::stored(0.),
			input: prelude::stored(ScrollMode::Idle),
			metrics: prelude::stored(prelude::ScrollEvent::default()),
		}
	}

	fn detach(self, input: ScrollMode) {
		if self.input.replace(input) == ScrollMode::FollowViewport {
			self.follow.set(0.);
			self.position.set_offset(self.top.get());
		}
	}

	fn target(self) -> f32 {
		self.index.get_untracked() as f32 * ROW_HEIGHT - self.top.get()
	}

	fn keep_visible(self, top: f32, data: Signal<Results>, pointer: Stored<Pointer>) {
		if self.input.get() != ScrollMode::Pointer {
			return;
		}

		// Only a user scroll can move the selection. A keyboard glide must
		// never overwrite its destination with a row that passes through.
		let height = self.metrics.get().size.height.0;
		let index = self.index.get_untracked();

		data.with_untracked(|results| {
			if let Some(target) = results.visible_replacement(index, top, height) {
				let revision = pointer.with(|p| p.revision);

				prelude::host_post(
					"air.select",
					serde_json::json!([results.generation, target, revision, true]),
				);
			}
		});
	}

	fn rebase(self, origin: f32) {
		// Convert a content-relative bar to the current viewport before
		// the keyboard or pointer takes over an unfinished scroll.
		if self.input.get() != ScrollMode::FollowViewport && self.top.get() != origin {
			self.position.set_offset(self.top.get() - origin);
			self.position.flatten_offset();
		}
	}

	fn scroll_to(self, viewport: ElementRef, top: f32, motion: ScrollMode) {
		let follow = motion == ScrollMode::FollowViewport;

		self.top.replace(top);
		self.input.replace(motion);
		self.follow.set(if follow { 1. } else { 0. });
		self.position.set_offset(if follow { 0. } else { top });
		viewport.scroll_to(prelude::point(prelude::px(0.), prelude::px(top)), motion.animated());
	}

	fn update(self, frame: &Frame, viewport: ElementRef) {
		let previous = self.index.get_untracked();
		let index = frame.selected;
		let prior = self.top.get();

		if frame.top.is_none()
			&& previous == index
			&& frame.rows.as_ref().is_none_or(|r| !r.is_empty())
		{
			return;
		}

		let metrics = self.metrics.get();
		let height = metrics.size.height.0.max(ROW_HEIGHT);
		let y = index as f32 * ROW_HEIGHT;
		let reveal = |origin: f32| origin.clamp((y + ROW_HEIGHT - height).max(0.), y);
		let mut animate = frame.rows.is_none() && motion_enabled();

		self.index.set(index);

		if let Some(first) = frame.top {
			let input = self.input.get();
			let scrolling = input == ScrollMode::FollowViewport;
			// Trackpad momentum can leave a partial row under the pointer.
			// During key repeat use the last destination, not an intermediate frame.
			let origin = if scrolling { prior } else { metrics.offset.y.0 };
			let visible = |row: usize| {
				let y = row as f32 * ROW_HEIGHT - origin;

				y >= -0.5 && y + ROW_HEIGHT <= height + 0.5
			};
			// A wheel or trackpad can move both rows off screen. The host's
			// first row then describes an old viewport. Move only far enough to
			// reveal the destination, even when an instant jump is necessary.
			let top = if frame.rows.is_none() { reveal(origin) } else { first as f32 * ROW_HEIGHT };
			let offscreen = !visible(previous) && !visible(index);

			if frame.rows.is_some()
				|| top != origin
				|| matches!(input, ScrollMode::Pointer | ScrollMode::FollowRow)
				|| (!animate && scrolling)
			{
				let motion = if !animate || top == origin || (top - origin).abs() > height * 2. {
					ScrollMode::Idle
				} else if offscreen {
					// Let the selected row carry its background into view.
					ScrollMode::FollowRow
				} else {
					ScrollMode::FollowViewport
				};

				animate &= !offscreen;

				if animate {
					self.rebase(origin);
				}

				self.scroll_to(viewport, top, motion);
			}
		} else if frame.rows.is_none() && previous != index && self.input.get().animated() {
			// A hover during key repeat should stop on the row under the pointer.
			let current = metrics.offset.y.0;
			let top = reveal(current);
			let motion = if animate && top != current {
				ScrollMode::FollowViewport
			} else {
				ScrollMode::Idle
			};

			if animate {
				self.rebase(current);
			}

			self.scroll_to(viewport, top, motion);
		}

		let destination = self.target();

		if !animate {
			self.position.set(destination);
		} else if previous != index || prior != self.top.get() {
			let mut distance = previous.abs_diff(index).min(5) as f32;
			let start = previous as f32 * ROW_HEIGHT - metrics.offset.y.0;

			// A pointer can pick a visible row after a long manual scroll.
			// Bring the highlight in from its previous direction without
			// animating through hundreds of invisible rows.
			if frame.top.is_none() && (start <= -ROW_HEIGHT || start >= height) {
				let direction = if previous < index { -1. } else { 1. };

				self.position.set(destination + direction * ROW_HEIGHT * 0.5);

				distance = 1.;
			}

			drop(self.position.timing(
				destination,
				92. + distance * 10.,
				Easing::Bezier(0.25, 0.45, 0.22, 1.),
			));
		}
	}

	fn background(self, data: Signal<Results>, appearance: Signal<RowColors>) -> impl IntoElement {
		prelude::view()
			.absolute()
			.left(ROW_INSETS.left)
			.right(move || data.with(|rows| rows.insets().right))
			.top(ROW_INSETS.top)
			.h(prelude::px(ROW_HEIGHT) - ROW_INSETS.top - ROW_INSETS.bottom)
			.rounded(prelude::px(8.))
			.bg(move || appearance.get().highlight)
			.opacity(move || data.with(|rows| if rows.rows.is_empty() { 0_f32 } else { 1_f32 }))
			.pointer_events(PointerEvents::None)
			.accessibility_elements_hidden(true)
			.bind_translate_y(&self.position.add(&self.scroll.mul(&self.follow)))
	}
}

// The highlight lives in the same content as the rows. Keyboard scrolling
// adds the native scroll offset while the list moves, then fixes the offset
// so manual scrolling, including rubber-banding, carries the highlight away.
#[derive(Clone, Copy, PartialEq)]
enum ScrollMode {
	Idle,
	Pointer,
	// Keep the bar in viewport coordinates during key repeat.
	FollowViewport,
	// Carry an offscreen highlight into view with its row.
	FollowRow,
}
impl ScrollMode {
	fn animated(self) -> bool {
		matches!(self, Self::FollowViewport | Self::FollowRow)
	}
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
	select: Select,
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
	app.host().handle("air.select", move |request| {
		let value = request.data();

		if let (Some((version, index)), Some(revision), Some(scrolled)) =
			(row_id(value), value[2].as_u64(), value[3].as_bool())
		{
			select(version, index, revision, scrolled);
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
	Root::of::<Launcher>().capabilities_json(r#"{"host":["air.open","air.select"]}"#)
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
	let selection = Selection::new();
	let pointer = prelude::stored(Pointer::default());
	let scroll = prelude::element_ref();
	let manual = move || {
		pointer.with(Pointer::cancel);
		selection.detach(ScrollMode::Pointer);
	};

	prelude::watch_scroll(
		move || scroll.node(),
		move |metrics| {
			selection.metrics.replace(*metrics);
			selection.keep_visible(metrics.offset.y.0, data, pointer);
		},
	);

	let scroller = prelude::signal((false, false));
	let motion = CalculationMotion { title: TextMotion::new(), detail: TextMotion::new() };

	prelude::effect(move || {
		if !motion_enabled() {
			motion.reset();
			selection.detach(ScrollMode::Idle);
			selection.position.set(selection.target());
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

		selection.update(&frame, scroll);

		pointer.with(|p| p.has_actions = frame.has_actions);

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
	});

	let results = prelude::list(
		move || data.with(|results| results.rows.len()),
		move |position| {
			prelude::dynamic(move || {
				data.with(|results| {
					results.row(
						position.index(),
						selection.index,
						pointer,
						appearance.get(),
						motion,
					)
				})
			})
		},
	)
	.estimated_item_size(prelude::px(ROW_HEIGHT))
	.viewport(ListViewport::Parent);

	prelude::scroll()
		.element_ref(&scroll)
		.scroll_value(&selection.scroll)
		.on_scroll_drag_start(move |_: &Point<Points>| manual())
		.on_wheel(move |_: &WheelEvent| manual())
		.on_scroll_end(move |offset: &Point<Points>| {
			selection.keep_visible(offset.y.0, data, pointer);
			selection.detach(ScrollMode::Idle);
		})
		.smooth_wheel(motion_enabled)
		.size_full()
		.child(prelude::view().child(selection.background(data, appearance)).child(results))
}

#[cfg(test)]
mod tests {
	use nsh_core::{
		ApproxTextEngine, Core, EventKind, EventPayload, FontVariant, MountBatch, MountItem,
		PointerEvents,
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

	fn choices() -> Value {
		serde_json::json!(
			(0..12)
				.map(|index| serde_json::json!({
					"title": format!("Result {index}"), "detail": "", "badge": "", "key": "", "enabled": true
				}))
				.collect::<Vec<_>>()
		)
	}

	fn choose(
		core: &mut Core<ApproxTextEngine>,
		selected: usize,
		top: Option<usize>,
	) -> MountBatch {
		let frame = serde_json::json!({
			"generation": 1, "selected": selected, "top": top, "dark": false, "contrast": false,
		});

		core.host_event("air.display", &Value::String(frame.to_string()));

		core.commit().unwrap_or_default()
	}

	#[test]
	fn one_highlight_retargets_without_moving_the_hit_areas() {
		let mut core = result_list(380.);
		let first = core.commit().unwrap();

		display(&mut core, 1, choices());

		let highlights = first
			.items
			.iter()
			.filter_map(|item| match item {
				MountItem::Frame { id, frame }
					if frame.origin == prelude::point(prelude::px(6.), prelude::px(1.))
						&& frame.size == prelude::size(prelude::px(368.), prelude::px(34.)) =>
					Some(*id),
				_ => None,
			})
			.collect::<Vec<_>>();

		assert_eq!(highlights.len(), 1);

		let highlight = highlights[0];

		assert!(first.items.iter().any(|item| matches!(item, MountItem::AnimationBindings { id, bindings }
            if *id == highlight && matches!(bindings.as_slice(),[(AnimationProp::Transform(_),_)]))));
		assert!(first.items.iter().any(|item| matches!(item, MountItem::ViewProps {id,props}
            if *id == highlight && props.pointer_events == PointerEvents::None)));
		assert!(timings(&first).is_empty());

		core.commit();

		let arrow = choose(&mut core, 1, Some(0));
		let hover = choose(&mut core, 0, None);

		for (batch, title) in [(&arrow, "Result 1"), (&hover, "Result 0")] {
			assert_eq!(timings(batch), [102.]);
			assert!(batch.items.iter().any(|item| matches!(item, MountItem::ViewProps {props,..}
                if props.accessibility.label.as_deref() == Some(title) && props.accessibility.state.selected)));
			assert!(!batch.items.iter().any(|item| matches!(
				item,
				MountItem::Animation(AnimationOp::Set { .. })
					| MountItem::Command { .. }
					| MountItem::Frame { .. }
			)));
		}

		assert!(timings(&choose(&mut core, 0, None)).is_empty());
		assert!(timings(&display(&mut core, 2, choices())).is_empty());
	}

	fn scrollable_results() -> (Core<ApproxTextEngine>, nsh_core::NodeId) {
		let mut core = result_list(380.);
		let mount = core.commit().unwrap();
		let parent = mount
			.items
			.iter()
			.find_map(|item| match item {
				MountItem::ScrollConfig { id, replaced: true, .. } => Some(*id),
				_ => None,
			})
			.unwrap();

		display(&mut core, 1, choices());

		core.commit();

		(core, parent)
	}

	fn manual_scroll(core: &mut Core<ApproxTextEngine>, parent: nsh_core::NodeId, rows: f32) {
		let offset = prelude::point(prelude::px(0.), prelude::px(rows * ROW_HEIGHT));

		core.set_scroll_offset(parent, offset, 2);
		core.component_event(parent, EventKind::ScrollEnd, &EventPayload::Scroll(offset));
		core.commit();
	}

	#[test]
	fn keyboard_reveals_the_target_after_manual_scrolling() {
		let (mut core, parent) = scrollable_results();

		choose(&mut core, 1, Some(0));

		let edge = choose(&mut core, 2, Some(1));

		assert!(edge.items.iter().any(|item| matches!(item,
            MountItem::Command {id, command: nsh_core::Command::ScrollTo {y, animated:true,..}}
                if *id == parent && *y == prelude::px(ROW_HEIGHT))));

		let next = choose(&mut core, 3, Some(2));

		assert!(next.items.iter().any(|item| matches!(item,
            MountItem::Command {id, command: nsh_core::Command::ScrollTo {y, animated:true,..}}
                if *id == parent && *y == prelude::px(2.*ROW_HEIGHT))));

		manual_scroll(&mut core, parent, 8.);

		let back = choose(&mut core, 2, Some(1));

		assert!(back.items.iter().any(|item| matches!(item,
            MountItem::Command {id, command: nsh_core::Command::ScrollTo {y, animated:false,..}}
                if *id == parent && *y == prelude::px(2.*ROW_HEIGHT))));
		assert!(timings(&back).is_empty());
	}

	#[test]
	fn manual_scroll_selects_only_when_the_old_row_leaves_the_viewport() {
		let mut results = super::Results {
			rows: serde_json::from_value(choices()).unwrap(),
			..Default::default()
		};
		let height = 7. * ROW_HEIGHT;

		assert_eq!(results.visible_replacement(0, ROW_HEIGHT - 1., height), None);
		assert_eq!(results.visible_replacement(0, ROW_HEIGHT, height), Some(1));
		assert_eq!(results.visible_replacement(0, ROW_HEIGHT + 6., height), Some(2));
		assert_eq!(results.visible_replacement(1, 500., height), Some(5));
		assert_eq!(results.visible_replacement(11, -34., height), Some(6));
		assert_eq!(results.visible_replacement(5, -34., height), None);
		assert_eq!(results.visible_replacement(11, 4.5 * ROW_HEIGHT, height), None);
		assert_eq!(results.visible_replacement(11, ROW_HEIGHT * 2.5, height), Some(8));

		results.rows[5].enabled = false;

		assert_eq!(results.visible_replacement(1, 500., height), Some(6));

		let (mut core, parent) = scrollable_results();
		let zero = prelude::point(prelude::px(0.), prelude::px(0.));

		core.host_event("air.cancelHover", &Value::from(42));
		core.component_event(parent, EventKind::ScrollDragStart, &EventPayload::Scroll(zero));

		manual_scroll(&mut core, parent, 8.);

		let mut requests = Vec::new();

		core.take_host_requests(&mut requests);

		assert!(matches!(requests.as_slice(), [HostRequest::Post { name, args }]
			if name == "air.select" && args == &serde_json::json!([1, 8, 42, true])));

		choose(&mut core, 8, None);
		choose(&mut core, 9, Some(8));
		manual_scroll(&mut core, parent, 3.);

		requests.clear();
		core.take_host_requests(&mut requests);

		assert!(requests.is_empty());
	}

	#[test]
	fn hover_reenters_locally_when_the_old_row_has_scrolled_away() {
		let (mut core, parent) = scrollable_results();

		manual_scroll(&mut core, parent, 8.);

		let hover = choose(&mut core, 9, None);

		assert_eq!(timings(&hover), [102.]);
		assert!(hover.items.iter().any(|item| matches!(item,
			MountItem::Animation(AnimationOp::Set { value, .. }) if *value == 8.5 * ROW_HEIGHT)));
		assert!(!hover.items.iter().any(|item| matches!(item, MountItem::Command { .. })));
	}

	#[test]
	fn arrows_recover_at_the_nearest_edge_after_a_wheel_scroll() {
		// The host still knows the last keyboard page. The list has moved one
		// row beyond the target in either direction.
		for (previous, origin, target, first) in [(1, 3., 2, 1), (4, 1., 3, 3)] {
			let (mut core, parent) = scrollable_results();

			choose(&mut core, previous, None);
			manual_scroll(&mut core, parent, origin);

			let back = choose(&mut core, target, Some(first));

			assert!(back.items.iter().any(|item| matches!(item,
				MountItem::Command {id, command: nsh_core::Command::ScrollTo {y, animated:true,..}}
					if *id == parent && *y == prelude::px(2.*ROW_HEIGHT))));
			assert!(timings(&back).is_empty());

			// Reverse before the first animation advances. The highlight is
			// still offscreen and should remain attached to its row.
			let reverse = choose(&mut core, previous, Some(first));

			assert!(timings(&reverse).is_empty());
			assert!(reverse.items.iter().any(|item| matches!(item,
				MountItem::Command {id, command: nsh_core::Command::ScrollTo {y, animated:true,..}}
					if *id == parent && *y == prelude::px(first as f32 * ROW_HEIGHT))));
		}
	}

	#[test]
	fn reduced_motion_and_voiceover_end_selection_motion() {
		for (reduce_motion, screen_reader) in [(true, false), (false, true)] {
			let mut core = result_list(380.);

			display(&mut core, 1, choices());

			assert_eq!(timings(&choose(&mut core, 1, None)), [102.]);

			core.set_environment(Environment {
				window: prelude::size(prelude::px(380.), prelude::px(ROW_HEIGHT * 2.)),
				os: Os::MacOs,
				idiom: Idiom::Desktop,
				reduce_motion,
				screen_reader,
				..Default::default()
			});

			let settled = core.commit().unwrap();

			assert!(
				settled.items.iter().any(
					|item| matches!(item, MountItem::Animation(AnimationOp::Set { value, .. })
                if *value == ROW_HEIGHT)
				)
			);

			let edge = choose(&mut core, 2, Some(1));

			assert!(timings(&edge).is_empty());
			assert!(edge.items.iter().any(|item| matches!(
				item,
				MountItem::Command {
					command: nsh_core::Command::ScrollTo { animated: false, .. },
					..
				}
			)));
		}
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
	fn hover_restarts_only_when_the_pointer_changes_rows() {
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

		frame["contrast"] = serde_json::json!(true);

		for dark in [true, false] {
			frame["dark"] = serde_json::json!(dark);

			let accessible = colors(&frame);

			assert_eq!(accessible, RowColors::new(dark, true, None));
			assert_eq!(accessible.muted, accessible.ink);
		}
	}
}
