// GUI Tween 0.1.2 (sivorytks/gui-tween-horizon, MIT), touch-safe OutCubic fade.
use std::cell::Cell;
use std::time::{Duration, Instant};
use super::{Game, Screen};
use horizon_client::hud::HudBatch;

thread_local! {
    static LAST: Cell<Option<(Screen, Instant, Instant)>> = const { Cell::new(None) };
    static START: Cell<Option<(usize, f32)>> = const { Cell::new(None) };
}

pub(super) fn begin(game: &Game<'_>, index: usize) {
    START.set(None);
    if game.screen == Screen::Playing || !game.native_on("gui_tween") {
        LAST.set(None);
        return;
    }
    let now = Instant::now();
    let opened = match LAST.get() {
        Some((screen, opened, last)) if screen == game.screen
            && now.duration_since(last) < Duration::from_millis(500) => opened,
        _ => now,
    };
    LAST.set(Some((game.screen, opened, now)));
    let t = now.duration_since(opened).as_secs_f32() / 0.16;
    if t < 1.0 {
        START.set(Some((index, 1.0 - 0.72 * (1.0 - t).powi(3))));
    }
}

pub(super) fn end(batch: &mut HudBatch) {
    if let Some((index, opacity)) = START.take()
        && let Some(vertices) = batch.vertices.get_mut(index..)
    {
        for v in vertices {
            let alpha = ((v.color >> 24) as f32 * opacity).round() as u32;
            v.color = (v.color & 0x00ff_ffff) | (alpha << 24);
        }
    }
}
