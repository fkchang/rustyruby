use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use std::ffi::{c_char, c_void, CString};

extern "C" {
    fn attach_canvas(parent: *mut c_void, url: *const c_char, left: *const c_char, right: *const c_char, preview_limit: usize);
}

pub fn attach(window: &gpui_kit::Window, sidebars: [&str; 2], preview_limit: usize) {
    let handle = HasWindowHandle::window_handle(window).unwrap();
    let RawWindowHandle::AppKit(view) = handle.as_raw() else {
        panic!("requires AppKit")
    };
    let port: u16 = std::env::var("CANVAS_PORT").unwrap().parse().unwrap();
    let url = CString::new(format!("http://127.0.0.1:{port}/canvas")).unwrap();
    // GPUI owns this live NSView on the main thread. AppKit retains its
    // subviews and the Objective-C side copies the URL during the call.
    let [left, right] = sidebars.map(|text| CString::new(text).unwrap());
    unsafe { attach_canvas(view.ns_view.as_ptr(), url.as_ptr(), left.as_ptr(), right.as_ptr(), preview_limit) }
}
