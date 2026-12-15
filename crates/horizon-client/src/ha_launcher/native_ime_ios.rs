//! iOS: the launcher's keyboard, pointer and file picker (ha_launcher/native_ime.rs on Android,
//! over StarlingActivity's editor). iOS's keyboard is winit's: asked for with
//! `Window::set_ime_allowed` ([`sync`], each frame of the launcher's window), it types through key
//! events (`insert_text`, `delete_backward`) that the launcher already reads (`type_key`).
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};

/// The keyboard is wanted (a field of the launcher's is being edited).
static WANTED: AtomicBool = AtomicBool::new(false);
/// What the window was last told, so `set_ime_allowed` runs only on a change.
static SHOWN: AtomicBool = AtomicBool::new(false);
static KEYS: Mutex<Vec<Key>> = Mutex::new(Vec::new());

#[derive(Clone, Copy)]
pub enum Key {
    Enter,
    Back,
    Backspace,
}

pub fn show(_text: &str) -> bool {
    WANTED.store(true, Ordering::Relaxed);
    true
}
/// iOS's secure entry is a text field's own; winit's keyboard has none, so a secret types as
/// plain text does (the launcher's field draws it masked).
pub fn show_secret(text: &str) -> bool {
    show(text)
}
pub fn hide() {
    WANTED.store(false, Ordering::Relaxed);
    KEYS.lock().unwrap_or_else(|e| e.into_inner()).clear();
}
/// The text arrives as key events, not as a mirror of the field: nothing here.
pub fn text() -> Option<String> {
    None
}
pub fn take_keys() -> Vec<Key> {
    std::mem::take(&mut *KEYS.lock().unwrap_or_else(|e| e.into_inner()))
}

/// The launcher's window shows or hides the keyboard as its fields want it.
pub fn sync(window: &winit::window::Window) {
    let wanted = WANTED.load(Ordering::Relaxed);
    if SHOWN.swap(wanted, Ordering::Relaxed) != wanted {
        window.set_ime_allowed(wanted);
    }
}

/// iOS gives an app's pointer no capture outside a game controller's scene; the launcher needs
/// none.
pub fn capture_mouse(_capture: bool) -> bool {
    false
}

/// Where the screen's visible part ends above the keyboard, in window pixels; None without one.
pub fn viewport_bottom() -> Option<u32> {
    horizon_gamecontroller::keyboard_top()
}

/// Files' picker, whose file comes back to `documents::picked` (Android's request 4101).
pub fn pick_document() -> bool {
    horizon_gamecontroller::pick(
        horizon_gamecontroller::Pick::Files,
        Box::new(crate::ha_launcher::documents::picked),
    )
}

/// iOS lays the window out under its own system bars and the sensor housing.
pub fn configure_screen(_immersive: bool, _avoid_cutout: bool) {}
pub fn refresh_bounds() {}
