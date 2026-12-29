//! The host owns the window and input method. Native Shell owns the virtual
//! result list. A row carries only display text and a generation-scoped index.
use std::{
	ffi::{CStr, c_char, c_void},
	ptr,
	rc::Rc,
};

use nsh_core::{
	AccessibilityState,
	prelude::{
		self, ComponentBuilder as _, Element as _, FontWeight, IntoElement, ListLayout as _,
		ParentElement as _, PointerEvents, Rgba, Signal, Styled as _, Text, component,
	},
};
use nsh_platform_macos::{
	App, AppOptions, AppView, Appearance, NativeComponent, Root,
	objc2::{MainThreadMarker, rc::Retained},
	objc2_app_kit::NSView,
};
use serde::Deserialize;
use serde_json::Value;

type Action = extern "C" fn(u64, u32);

type Image = extern "C" fn(*mut c_void, u64, u32);

struct Icon(Retained<NSView>, Image);
impl NativeComponent for Icon {
	fn view(&self) -> Retained<NSView> {
		self.0.clone()
	}

	fn set_prop(&mut self, name: &str, data: Option<&Value>) {
		if name == "item"
			&& let Some(data) = data
			&& let (Some(version), Some(row)) = (data[0].as_u64(), data[1].as_u64())
		{
			(self.1)(ptr::from_ref(&*self.0).cast_mut().cast(), version, row as u32);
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
}

#[derive(PartialEq, Deserialize)]
struct Frame {
	generation: u64,
	dark: bool,
	contrast: bool,
	selected: usize,
	top: Option<usize>,
	rows: Option<Vec<Row>>,
}

#[derive(Default, PartialEq)]
struct Results {
	generation: u64,
	dark: bool,
	contrast: bool,
	rows: Vec<Row>,
}
impl Results {
	fn row(&self, index: usize, selected: Signal<usize>) -> Option<impl IntoElement + use<>> {
		let row = self.rows.get(index)?;
		let generation = self.generation;
		let color = |dark, light| prelude::rgb(if self.dark { dark } else { light });
		let ink = color(0xfafaff, 0x14151a);
		let muted = if self.contrast { ink } else { color(0xbfc1ca, 0x50535d) };
		let accent = color(0x8dc4ff, 0x005dc9);
		let hover = Rgba { a: 0.075, ..ink };
		let highlight = Rgba { a: if self.contrast { 0.32 } else { 0.19 }, ..accent };
		let icon = prelude::native("AirImage")
			.prop("item", serde_json::json!([generation, index]))
			.size(prelude::px(34.))
			.pointer_events(PointerEvents::None)
			.flex_shrink_0();
		let title = label(&row.title, 15., ink).font_weight(FontWeight::MEDIUM);
		let subtitle = (!row.detail.is_empty()).then(|| label(&row.detail, 12., muted));
		let detail = prelude::view()
			.flex_1()
			.min_w(prelude::px(0.))
			.gap(prelude::px(1.))
			.child(title)
			.child(subtitle);
		let badge = (!row.badge.is_empty()).then(|| label(&row.badge, 12., muted).flex_shrink_0());
		let key = (!row.key.is_empty())
			.then(|| label(&row.key, 12., muted).font_weight(FontWeight::MEDIUM).flex_shrink_0());
		let content = prelude::view()
			.flex_row()
			.items_center()
			.gap(prelude::px(12.))
			.w_full()
			.h_full()
			.px(prelude::px(12.))
			.child(icon)
			.child(detail)
			.child(badge)
			.child(key);
		let spoken = [&row.title, &row.detail, &row.badge, &row.key]
			.into_iter()
			.filter(|s| !s.is_empty())
			.cloned()
			.collect::<Vec<_>>()
			.join(", ");
		let button = nsh_base::button()
			.disabled(!row.enabled)
			.accessibility_label(spoken)
			.accessibility_state(move || AccessibilityState {
				selected: selected.get() == index,
				..Default::default()
			})
			.on_press(move || {
				prelude::host_post("air.open", serde_json::json!([generation, index]))
			})
			.rounded(prelude::px(13.))
			.cursor_pointer()
			.bg(move || if selected.get() == index { highlight } else { Rgba { a: 0., ..ink } })
			.hover(move |s| s.bg(if selected.get() == index { highlight } else { hover }))
			.active(move |s| s.bg(Rgba { a: 0.32, ..accent }))
			.flex_1()
			.child(content);

		Some(
			prelude::view()
				.h(prelude::px(50.))
				.py(prelude::px(1.))
				.px(prelude::px(8.))
				.child(button),
		)
	}
}

struct Surface {
	app: Rc<AppView>,
	dark: Option<bool>,
}

/// Create a main-thread surface and return a borrowed AppKit view.
///
/// # Safety
/// The host must supply process-lifetime callbacks and a writable view slot.
/// Keep the surface alive for as long as the window uses the view.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_create(
	event: Action,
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

		if let (Some(version), Some(index)) = (value[0].as_u64(), value[1].as_u64()) {
			event(version, index as u32);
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
		let root = Root::of::<Launcher>().capabilities_json(r#"{"host":["air.open"]}"#);

		surface.app.load(App::Rust(root));
	}

	surface.app.host().send("air.display", Value::String(text.to_owned())).is_ok()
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

fn label(text: &str, size: f32, ink: Rgba) -> Text {
	prelude::text(text.to_owned()).text_size(prelude::px(size)).text_color(ink).truncate()
}

#[component]
fn Launcher() -> impl IntoElement {
	let data = prelude::signal(Rc::new(Results::default()));
	let selected = prelude::signal(0_usize);
	let scroll = prelude::element_ref();

	prelude::on_host_event("air.display", move |message| {
		let Some(payload) = message.as_str() else { return };
		let Ok(frame) = serde_json::from_str::<Frame>(payload) else { return };

		if let Some(rows) = frame.rows {
			data.set(Rc::new(Results {
				generation: frame.generation,
				rows,
				dark: frame.dark,
				contrast: frame.contrast,
			}));
		}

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
					data.with(|results| results.row(position.index(), selected))
				})
			},
		)
		.element_ref(&scroll)
		.estimated_item_size(prelude::px(50.))
		.flex_1(),
	)
}
