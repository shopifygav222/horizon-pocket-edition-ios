//! iOS: the launcher (Play, the mods, packs and shaders catalogs with Modrinth, what is
//! installed, the settings and the wardrobe) in the app's one process, before the game.
//!
//! Android runs the launcher and the game in separate starts of its activity ([`super::play`]
//! restarts it). iOS has one winit event loop and cannot start itself again, so the app's handler
//! (horizon-ios-game's app.rs) runs [`Launcher`] first, and once Play asks for the game
//! ([`play`]) it closes the launcher's window and starts the game in the same loop. The engine
//! registers its mods once a process: the launcher touches none of that, so the game starts as
//! it would without it.
use super::catalog::{Config, OnboardingState};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use winit::application::ApplicationHandler;
use winit::event::{DeviceEvent, DeviceId, StartCause, WindowEvent};
use winit::event_loop::ActiveEventLoop;
use winit::window::WindowId;

/// Set by Play: the instance folder the game runs in.
static PLAY: Mutex<Option<PathBuf>> = Mutex::new(None);

/// What this start of the app runs, from the game folder `home`: the launcher, unless the
/// chosen instance opens directly (or the previous game asked for the launcher, which
/// [`super::start`] reads from the private files).
pub fn start(private: &Path, home: &Path) -> Option<PathBuf> {
    match super::start(private, home) {
        super::Start::Launcher => None,
        super::Start::Game(instance) => Some(instance),
    }
}

/// Play: the game starts once the launcher's callback returns ([`take_play`]). Android starts
/// the app again here (`StarlingActivity.restart`).
pub fn play(installed: bool) -> Result<(), String> {
    let home = super::backend::data_dir();
    let mut config = Config::load(&home);
    // The launcher's own first-run question (open the launcher or the game next time) was
    // answered in the launcher: Android's game asks it again after its setup, iOS's needn't.
    if config.onboarding == OnboardingState::Chosen {
        config.onboarding = OnboardingState::Complete;
        config
            .save(&home)
            .map_err(|error| format!("Could not save your choice. {error}"))?;
    }
    let instance = config.profile_home(&home);
    std::fs::create_dir_all(&instance)
        .map_err(|error| format!("Could not make the instance's folder. {error}"))?;
    log::info!(
        "Launcher: Play ({}), instance {}",
        if installed { "installed" } else { "setup" },
        instance.display()
    );
    *PLAY.lock().unwrap_or_else(|e| e.into_inner()) = Some(instance);
    Ok(())
}

/// The instance Play chose, once.
pub fn take_play() -> Option<PathBuf> {
    PLAY.lock().unwrap_or_else(|e| e.into_inner()).take()
}

/// Before the game starts in `instance` of the game folder `home`: what the launcher's
/// settings ask of the game's run (the performance recording, the interface's scale), and for
/// an instance of its own, its folder as the game's (`--game-dir`: saves, packs, mods, options)
/// and its logs' (`--home`), as Android's game runs in it.
pub fn game_starting(home: &Path, instance: &Path, args: &mut Vec<String>) {
    super::game_started(home, instance);
    if instance == home {
        return;
    }
    for option in ["--game-dir", "--home"] {
        if !args.iter().any(|arg| arg == option) {
            args.push(option.to_owned());
            args.push(instance.display().to_string());
        }
    }
}

/// The launcher's window and pages, as the app's handler runs them.
pub struct Launcher(super::launcher::Launcher);

impl Launcher {
    /// The launcher over the game folder `home`.
    pub fn new(home: PathBuf) -> Self {
        super::backend::initialize(home.clone());
        Self(super::launcher::Launcher::new(home))
    }

    /// The keyboard follows the launcher's fields.
    fn sync_keyboard(&self) {
        if let Some(window) = self.0.window() {
            super::native_ime::sync(window);
        }
    }
}

impl ApplicationHandler for Launcher {
    fn new_events(&mut self, event_loop: &ActiveEventLoop, cause: StartCause) {
        self.0.new_events(event_loop, cause);
    }
    fn resumed(&mut self, event_loop: &ActiveEventLoop) {
        self.0.resumed(event_loop);
    }
    fn window_event(&mut self, event_loop: &ActiveEventLoop, id: WindowId, event: WindowEvent) {
        self.0.window_event(event_loop, id, event);
    }
    fn device_event(&mut self, event_loop: &ActiveEventLoop, id: DeviceId, event: DeviceEvent) {
        self.0.device_event(event_loop, id, event);
    }
    fn about_to_wait(&mut self, event_loop: &ActiveEventLoop) {
        self.0.about_to_wait(event_loop);
        self.sync_keyboard();
    }
    fn suspended(&mut self, event_loop: &ActiveEventLoop) {
        self.0.suspended(event_loop);
    }
    fn exiting(&mut self, event_loop: &ActiveEventLoop) {
        self.0.exiting(event_loop);
    }
    fn memory_warning(&mut self, event_loop: &ActiveEventLoop) {
        self.0.memory_warning(event_loop);
    }
}

impl Drop for Launcher {
    /// The keyboard goes with the launcher's window; the game asks for its own.
    fn drop(&mut self) {
        super::native_ime::hide();
    }
}
