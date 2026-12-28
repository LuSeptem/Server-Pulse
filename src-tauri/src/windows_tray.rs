use windows_sys::Win32::{
    Foundation::{HWND, LPARAM, LRESULT, WPARAM},
    UI::{
        Shell::{DefSubclassProc, SetWindowSubclass},
        WindowsAndMessaging::{
            GetSystemMetrics, GetWindowLongW, SetWindowLongW, GWL_EXSTYLE, SM_CXSMICON,
            STYLESTRUCT, WM_STYLECHANGING, WS_EX_APPWINDOW, WS_EX_TOOLWINDOW,
        },
    },
};

fn monitor_style(style: u32) -> u32 {
    (style & !WS_EX_APPWINDOW) | WS_EX_TOOLWINDOW
}

// Tao rewrites the extended styles when changing e.g. always-on-top.
// Keep the tool window flag through those updates and Explorer restarts.
unsafe extern "system" fn monitor_proc(
    hwnd: HWND,
    msg: u32,
    wp: WPARAM,
    lp: LPARAM,
    _id: usize,
    _data: usize,
) -> LRESULT {
    if msg == WM_STYLECHANGING && wp as i32 == GWL_EXSTYLE {
        // Windows supplies a writable STYLESTRUCT for WM_STYLECHANGING.
        let change = &mut *(lp as *mut STYLESTRUCT);
        change.styleNew = monitor_style(change.styleNew);
    }
    DefSubclassProc(hwnd, msg, wp, lp)
}

pub fn configure_monitor(window: tauri::Window) {
    if window.label() != "main" {
        return;
    }
    if let Ok(hwnd) = window.hwnd() {
        let hwnd = hwnd.0 as HWND;
        // The window-ready hook runs on the owning UI thread.
        unsafe {
            SetWindowSubclass(hwnd, Some(monitor_proc), 1, 0);
            let style = GetWindowLongW(hwnd, GWL_EXSTYLE);
            SetWindowLongW(hwnd, GWL_EXSTYLE, monitor_style(style as u32) as i32);
        }
    }
}

fn icon_for_size(size: u32) -> Option<tauri::image::Image<'static>> {
    let bytes = include_bytes!("../../assets/server-pulse.ico");
    let icons = ico::IconDir::read(std::io::Cursor::new(bytes)).ok()?;
    let entry = icons.entries().iter().min_by_key(|entry| {
        (entry.width().abs_diff(size), entry.width() < size)
    })?;
    let pixels = entry.decode().ok()?.into_rgba_data();
    Some(tauri::image::Image::new_owned(pixels, entry.width(), entry.height()))
}

pub fn tray_icon() -> Option<tauri::image::Image<'static>> {
    icon_for_size(unsafe { GetSystemMetrics(SM_CXSMICON) } as u32)
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows_sys::Win32::UI::WindowsAndMessaging::WS_EX_TOPMOST;

    #[test]
    fn monitor_stays_off_taskbar_and_keeps_topmost() {
        let expected = WS_EX_TOOLWINDOW | WS_EX_TOPMOST;
        assert_eq!(monitor_style(WS_EX_APPWINDOW | WS_EX_TOPMOST), expected);
        assert_eq!(monitor_style(expected), expected);
    }

    #[test]
    fn tray_uses_native_small_icon_frames() {
        for size in [16, 20, 24, 32, 48] {
            let icon = icon_for_size(size).unwrap();
            assert_eq!((icon.width(), icon.height()), (size, size));
        }
    }
}
