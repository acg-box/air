//! Air's command engine and embedded Native Shell view.
mod calculator;
mod search;
#[cfg(target_os = "macos")] mod surface;

use std::{
	cell::RefCell,
	ffi::{CStr, CString, c_char},
	ptr,
};

use search::{DEFAULT_KEYWORDS, Index};

thread_local! {
	// Each window owner runs its index and queries on the main thread.
	static INDEX: RefCell<Index> = RefCell::default();
}

/// Return the default keywords by command ID as UTF-8 JSON. Release once with `air_free`.
#[unsafe(no_mangle)]
pub extern "C" fn air_default_keywords() -> *mut c_char {
	CString::new(DEFAULT_KEYWORDS).map_or(ptr::null_mut(), CString::into_raw)
}

/// Replace the command index and keyword routes together without retaining any host pointers.
///
/// # Safety
/// `catalog` must point to a valid, NUL-terminated JSON object with items and keywords.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_index(catalog: *const c_char) -> bool {
	if catalog.is_null() {
		return false;
	}

	// SAFETY: The caller lends an immutable C string until this function returns.
	let bytes = unsafe { CStr::from_ptr(catalog) }.to_bytes();
	let Ok(catalog) = serde_json::from_slice(bytes) else { return false };
	let Some(index) = Index::build(catalog) else { return false };

	INDEX.set(index);

	true
}

/// Return a UTF-8 JSON response. Release it once with `air_free`.
///
/// # Safety
/// `query` must be a valid, NUL-terminated UTF-8 string for this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_search(query: *const c_char) -> *mut c_char {
	if query.is_null() {
		return ptr::null_mut();
	}

	// SAFETY: The host supplies a live C string.
	let Ok(query) = unsafe { CStr::from_ptr(query) }.to_str() else { return ptr::null_mut() };

	INDEX.with_borrow(|index| {
		serde_json::to_vec(&index.query(query))
			.ok()
			.and_then(|bytes| CString::new(bytes).ok())
			.map_or(ptr::null_mut(), CString::into_raw)
	})
}

/// Release one JSON string returned by Air.
///
/// # Safety
/// `value` must be null or a live pointer returned by `air_search`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_free(value: *mut c_char) {
	if !value.is_null() {
		// SAFETY: This consumes the original allocation exactly once.
		drop(unsafe { CString::from_raw(value) });
	}
}
