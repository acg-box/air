//! Air's command engine and embedded Native Shell view.
mod calculator;
mod search;
#[cfg(target_os = "macos")] mod surface;

use std::{
	cell::RefCell,
	ffi::{CStr, CString, c_char},
	ptr,
};

use search::Index;

thread_local! {
	// Each window owner runs its index and queries on the main thread.
	static INDEX: RefCell<Index> = RefCell::default();
}

/// Replace the command index without retaining any host pointers.
///
/// # Safety
/// `items` must point to a valid, NUL-terminated JSON array for this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn air_index(items: *const c_char) -> bool {
	if items.is_null() {
		return false;
	}

	// SAFETY: The caller lends an immutable C string until this function returns.
	let bytes = unsafe { CStr::from_ptr(items) }.to_bytes();
	let Ok(items) = serde_json::from_slice(bytes) else { return false };

	INDEX.set(Index::build(items));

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

/// Release one search result.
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
