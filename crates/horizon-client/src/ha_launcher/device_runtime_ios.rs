//! iOS: the launcher's device preferences for the game's run (ha_launcher/device_runtime.rs on
//! Android, which also drives libandroid's frame rate, performance hints and gyroscope). The
//! choices are kept the same way; ProMotion's rate and the gyroscope are iOS's own (ios.rs,
//! horizon-gamecontroller), which the game asks for itself.
use crate::ha_launcher::device_preferences::Settings;
use std::sync::atomic::{AtomicU32, Ordering};

pub struct Frame {
    pub hz: u16,
    pub active: bool,
}

/// iOS's display link paces the game; nothing to ask of the system here.
pub fn frame(_enabled: bool, hz: u16, active: bool) -> Frame {
    Frame { hz, active }
}
pub fn gyro(_enabled: bool, _sensitivity: f32, _rotation: i32) -> [f32; 2] {
    [0.0; 2]
}
pub fn diagnostics() -> serde_json::Value {
    serde_json::json!({ "system": "ios" })
}
pub fn suspend() {}

// One atomic snapshot avoids mixing frequency and flags, as Android's.
static PREFERENCES: AtomicU32 = AtomicU32::new(0);
pub fn configure(mut settings: Settings) {
    settings.sanitize();
    let bits = u32::from(settings.display_hz)
        | (u32::from(settings.performance_hints) << 16)
        | (u32::from(settings.gpu_profile) << 17);
    PREFERENCES.store(bits, Ordering::Relaxed);
}
pub fn preferences() -> Settings {
    let bits = PREFERENCES.load(Ordering::Relaxed);
    Settings {
        display_hz: bits as u16,
        performance_hints: bits & (1 << 16) != 0,
        gpu_profile: bits & (1 << 17) != 0,
    }
}
