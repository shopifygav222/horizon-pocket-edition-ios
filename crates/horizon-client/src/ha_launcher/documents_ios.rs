//! iOS: the file Files' picker chose for the launcher's import (Android's comes back through
//! `document_result`, a `content://` document read over JNI). iOS copies a picked file into the
//! app first: it is read as any file, and staged as Android's document is (`stage`), so the same
//! checks, kinds and collision choices apply.
use super::{Result, STATE, notice, stage};
use std::path::PathBuf;

/// `horizon_gamecontroller::pick`'s answer, on a thread of its own: empty when cancelled.
pub fn picked(paths: Vec<PathBuf>) {
    let pending = STATE
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .request
        .take();
    let Some(pending) = pending else {
        notice("Import interrupted. Choose the file again.", false);
        return;
    };
    let Some(path) = paths.into_iter().next() else {
        notice("Import cancelled", false);
        return;
    };
    STATE.lock().unwrap_or_else(|e| e.into_inner()).working = true;
    let result = (|| -> Result<()> {
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or("The chosen file has no name")?
            .to_owned();
        let input = std::fs::File::open(&path)?;
        stage(pending, input, name)
    })();
    STATE.lock().unwrap_or_else(|e| e.into_inner()).working = false;
    if let Err(error) = result {
        notice(format!("Import failed: {error}"), false);
    }
}
