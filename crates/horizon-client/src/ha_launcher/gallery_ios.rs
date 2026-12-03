//! iOS: a PNG the launcher exports (a skin, a screenshot) goes to Photos, as Android's goes to
//! Pictures through MediaStore (ha_launcher/gallery.rs). Photos asks the player once for leave
//! to add to the library.
use std::path::Path;
use std::sync::Mutex;

static RESULTS: Mutex<Vec<Result<String, String>>> = Mutex::new(Vec::new());

pub fn save(file: &Path) -> Result<(), String> {
    let name = file
        .file_name()
        .and_then(|n| n.to_str())
        .ok_or("Invalid filename")?
        .to_owned();
    let path = file.to_str().ok_or("Invalid filename")?;
    let result = if horizon_gamecontroller::save_to_photos(path) {
        Ok(format!("Saved '{name}' to Photos."))
    } else {
        // Without leave to add to Photos, the share sheet still saves it (Save Image, Files).
        if horizon_gamecontroller::share(file) {
            Ok(format!("Share '{name}' to save it."))
        } else {
            Err(format!("Photos did not take '{name}'."))
        }
    };
    RESULTS
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .push(result);
    Ok(())
}

pub fn poll() -> Vec<Result<String, String>> {
    std::mem::take(&mut *RESULTS.lock().unwrap_or_else(|e| e.into_inner()))
}
