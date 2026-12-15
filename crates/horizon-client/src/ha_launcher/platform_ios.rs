//! iOS: the launcher's system services (ha_launcher/platform.rs on Android, through JNI), from
//! the app's own UIKit hooks (horizon-gamecontroller): the keyboard, links, the clipboard, the
//! Files app and the screen's density. Same names and answers as Android's, so the launcher's
//! pages call them unchanged.
use crate::ha_launcher::client::osk::Output;
use std::cell::RefCell;

thread_local! {
    /// The text the launcher's field holds while the keyboard is up, as Android's `EDIT`.
    static EDIT: RefCell<Option<String>> = const { RefCell::new(None) };
}

/// A controller's rumble: iOS lends an app no pad motors without a Core Haptics engine of its
/// own, so the phone's own tap stands in, as the touch controls' (ios.rs `vibrate`).
pub fn vibrate(pulse: crate::ha_launcher::client::gamepad::Pulse) {
    if pulse.strong.max(pulse.weak) > 0.0 && pulse.millis > 0 {
        crate::android::vibrate(pulse.millis);
    }
}
pub fn cancel_vibration() {}

pub fn clipboard_get() -> Option<String> {
    horizon_gamecontroller::clipboard_text().filter(|text| !text.is_empty())
}
pub fn clipboard_set(text: &str) {
    let _ = horizon_gamecontroller::set_clipboard_text(text);
}
/// The sign-in code, for the browser's page. iOS's pasteboard has no "sensitive" flag in the
/// API this app uses; the code is short-lived and useless once the sign-in ends.
pub fn copy_login_code(text: &str) -> bool {
    horizon_gamecontroller::set_clipboard_text(text)
}

/// iOS turns the window with the phone, as the app's Info.plist allows.
pub fn set_orientation(_orientation: crate::ha_launcher::catalog::Orientation) {}

/// The app's caches (`Library/Caches`), which iOS may empty while the app is closed: the
/// imports stage there, as in Android's cache directory.
pub fn cache_dir() -> Option<std::path::PathBuf> {
    let home = std::env::var_os("HOME")?;
    let dir = std::path::PathBuf::from(home).join("Library/Caches");
    std::fs::create_dir_all(&dir).ok()?;
    Some(dir)
}

/// The source of this build (PolyForm Shield §3a: each release's full source is public).
pub fn open_repository() -> bool {
    open_url("https://github.com/vetcuongje-boop/horizon-pocket-edition-ios")
}

/// One of the launcher's folders in the Files app (the game folder is the app's Documents,
/// which Files shows under the app's name); the reports are the app's private diagnostics,
/// shared as files instead.
pub fn open_documents(id: &str) -> bool {
    let path = if id == "reports" {
        crate::ha_launcher::client::logging::private_home().join("performance")
    } else {
        match crate::ha_launcher::document_store::path_of(
            &crate::ha_launcher::backend::data_dir(),
            id,
        ) {
            Some(path) => path,
            None => return false,
        }
    };
    let _ = std::fs::create_dir_all(&path);
    crate::ha_launcher::client::platform::open_folder(&path) == Some(true)
}

/// Web links only, as Android's.
pub fn open_url(url: &str) -> bool {
    (url.starts_with("https://") || url.starts_with("http://"))
        && horizon_gamecontroller::open_url(url)
}

/// What Android reports of its power state, from iOS's: Low Power Mode and the thermal state.
pub fn performance_power() -> serde_json::Value {
    match horizon_gamecontroller::power() {
        Some((low_power, thermal)) => serde_json::json!({
            "system": "ios",
            "power_save": low_power,
            "thermal_status": thermal,
        }),
        None => serde_json::Value::Null,
    }
}

/// Whether the keyboard is up for one of the launcher's fields.
pub fn active() -> bool {
    EDIT.with(|e| e.borrow().is_some())
}

/// iOS apps do not close themselves.
pub fn finish() {}

pub fn capture_mouse(capture: bool) -> bool {
    crate::ha_launcher::native_ime::capture_mouse(capture)
}

pub fn show_secret(text: &str) {
    if crate::ha_launcher::native_ime::show_secret(text) {
        EDIT.with(|e| *e.borrow_mut() = Some(text.into()));
    }
}
pub fn show(text: &str) {
    if crate::ha_launcher::native_ime::show(text) {
        EDIT.with(|e| *e.borrow_mut() = Some(text.into()));
    }
}
pub fn show_multiline(text: &str) {
    show(text);
}
pub fn hide() {
    EDIT.with(|e| *e.borrow_mut() = None);
    crate::ha_launcher::native_ime::hide();
}

/// iOS's keyboard types through winit's key events, which the launcher's window already turns
/// into its fields' edits (`type_key`): only the keyboard's own keys (Done) come from here.
pub fn poll() -> Vec<Output> {
    if !active() {
        return Vec::new();
    }
    crate::ha_launcher::native_ime::take_keys()
        .into_iter()
        .map(|key| {
            use crate::ha_launcher::native_ime::Key;
            match key {
                Key::Enter => Output::Enter,
                Key::Back => Output::Close,
                Key::Backspace => Output::Backspace,
            }
        })
        .collect()
}

/// Field hit tests use the same GUI coordinates as the touch menus.
pub fn field_at(p: [f32; 2]) -> bool {
    crate::ha_launcher::client::widgets::last_targets()
        .iter()
        .any(|t| {
            let [x, y, w, h] = t.rect;
            t.kind == crate::ha_launcher::client::widgets::Kind::Field
                && (x..x + w).contains(&p[0])
                && (y..y + h).contains(&p[1])
        })
}

/// Microsoft's sign-in pages only, as Android's: the same checks, then Safari.
pub fn open_login_url(url: &str) -> Result<(), String> {
    let fixed = [
        "https://www.microsoft.com/link",
        "https://microsoft.com/link",
        "https://microsoft.com/devicelogin",
        "https://www.microsoft.com/devicelogin",
        "https://aka.ms/mce-reviewappid",
    ]
    .contains(&url);
    let verification = url::Url::parse(url).is_ok_and(|u| {
        let pairs = u.query_pairs().collect::<Vec<_>>();
        u.scheme() == "https"
            && matches!(u.host_str(), Some("microsoft.com" | "www.microsoft.com"))
            && matches!(u.path(), "/link" | "/devicelogin")
            && u.username().is_empty()
            && u.password().is_none()
            && u.port_or_known_default() == Some(443)
            && u.fragment().is_none()
            && pairs.len() == 1
            && pairs[0].0 == "otc"
            && pairs[0].1.len() <= 32
            && pairs[0]
                .1
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-')
    });
    let authorize = url::Url::parse(url).is_ok_and(|u| {
        u.scheme() == "https"
            && u.host_str() == Some("login.microsoftonline.com")
            && u.port_or_known_default() == Some(443)
            && u.username().is_empty()
            && u.password().is_none()
            && u.path() == "/consumers/oauth2/v2.0/authorize"
            && u.fragment().is_none()
    });
    if !fixed && !authorize && !verification {
        return Err("Unexpected Microsoft sign-in URL.".into());
    }
    if horizon_gamecontroller::open_url(url) {
        Ok(())
    } else {
        Err("Safari could not open the sign-in page.".into())
    }
}

/// GameController tells the launcher's pad apart itself (ios.rs `pad_state`).
pub fn poll_gamepad_connections() {}

/// The screen's points-to-pixels scale (2 or 3 on an iPhone), Android's density.
pub fn display_density() -> f32 {
    horizon_gamecontroller::screen_scale()
        .map_or(2.0, |scale| scale as f32)
        .clamp(1.0, 5.0)
}

/// The interface's rotation, as Android's display rotation (0–3).
pub fn display_rotation() -> i32 {
    horizon_gamecontroller::interface_rotation()
}
