// GUI Tween 0.1.2, sivorytks/gui-tween-horizon 253a6dd (MIT).
// The upstream easing, zoom, name and window timelines run on real elapsed time.
use super::{Game, Screen};
use gui_tween_core::{hotbar::Hotbar, settings::Settings, window::WindowState};
use horizon_client::hud::{HudBatch, HudVertex};
use std::{cell::RefCell, time::Instant};

pub(super) const CONTROLS: [(&str, &str); 5] = [
    ("windows", "Inventory and windows"),
    ("chat", "Chat"),
    ("hotbar", "Hotbar selection"),
    ("items", "Item zoom and names"),
    ("hud", "HUD and boss bars"),
];

pub(super) fn enabled(game: &Game<'_>, key: &str) -> bool {
    game.native_setting("gui_tween", key).as_deref() != Some("false")
}

struct State {
    clock: Instant,
    window: WindowState,
    screen: Option<Screen>,
    key: u8,
    start: Option<(usize, f32, f32, f32)>,
    hotbar: Hotbar,
    last: Option<f32>,
    selection: f32,
    swings: u32,
    layers: [(f32, f32); 11],
    config: Settings,
}

thread_local! {
    static STATE: RefCell<State> = RefCell::new(State {
        clock: Instant::now(), window: WindowState::default(), screen: None, key: 0,
        start: None, hotbar: Hotbar::default(), last: None, selection: 0., swings: 0,
        layers: [(-100., 0.); 11], config: Settings::default(),
    });
}

fn fade(vertices: &mut [HudVertex], opacity: f32, dy: f32) {
    for v in vertices {
        v.pos[1] += dy;
        let alpha = ((v.color >> 24) as f32 * opacity.clamp(0., 1.)).round() as u32;
        v.color = (v.color & 0x00ff_ffff) | (alpha << 24);
    }
}

pub(super) fn begin(game: &Game<'_>, index: usize) {
    STATE.with_borrow_mut(|s| {
        s.start = None;
        let chat = game.screen == Screen::Chat;
        if game.screen == Screen::Playing || !game.native_on("gui_tween")
            || !enabled(game, if chat { "chat" } else { "windows" })
        {
            s.screen = None;
            return;
        }
        if s.screen.replace(game.screen) != Some(game.screen) {
            s.key = s.key.wrapping_add(1);
        }
        if let Some(frame) = s.window.frame(Some(s.key), s.clock.elapsed().as_secs_f64(), &s.config) {
            // Bound motion so the panel stays within a finger width of its hit targets.
            let dx = frame.dx.clamp(-5., 5.);
            let dy = if chat { 8. * (1. - frame.alpha) } else { frame.dy.clamp(-5., 5.) };
            s.start = Some((index, frame.alpha, dx, dy));
        }
    });
}

pub(super) fn end(batch: &mut HudBatch) {
    STATE.with_borrow_mut(|s| {
        if let Some((index, alpha, dx, dy)) = s.start.take()
            && let Some(vertices) = batch.vertices.get_mut(index..)
        {
            fade(vertices, alpha, dy);
            for v in vertices { v.pos[0] += dx; }
        }
    });
}

pub(super) fn hotbar(game: &Game<'_>, draws: &mut [horizon_client::hud_layout::GuiDraw]) {
    if !game.native_on("gui_tween") || game.selected >= 9 { return; }
    STATE.with_borrow_mut(|s| {
        let now = s.clock.elapsed().as_secs_f32() * 20.;
        let dt = s.last.replace(now).map_or(20., |t| now - t);
        let target = game.selected as f32 * 20.;
        let full = game.inventory[game.selected].is_some();
        if dt > 10. {
            s.hotbar.reset_transient(game.selected, full);
            s.selection = target;
        }
        if s.swings != game.swings_started {
            s.swings = game.swings_started;
            if dt <= 10. { s.hotbar.attack(game.selected); }
        }
        s.hotbar.advance(dt.clamp(0., 2.), game.using.map(|(slot, _)| (slot, false)));
        s.hotbar.advance_zoom(dt, &s.config.hud);
        s.hotbar.select(game.selected, full, now, true);
        s.selection += (target - s.selection) * (1. - (-1.3 * dt).exp());
        if enabled(game, "hotbar") {
            let [dx, dy] = s.hotbar.lack(now, &s.config.hud);
            for draw in draws {
                if let horizon_client::hud_layout::GuiDraw::Sprite { sprite, x, y, .. } = draw
                    && sprite.as_ref() == "hud/hotbar_selection"
                {
                    *x += (s.selection - target + dx).round() as i32;
                    *y += dy.round() as i32;
                }
            }
        }
    });
}

pub(super) fn item(slot: usize, center: [f32; 2], vertices: &mut [HudVertex]) {
    if slot >= 9 { return; }
    STATE.with_borrow(|s| {
        let (scale, angle) = s.hotbar.item_motion(slot, &s.config.hud);
        let zoom = scale * s.hotbar.zoom(slot, &s.config.hud);
        let (sin, cos) = angle.to_radians().sin_cos();
        for v in vertices {
            let x = v.pos[0] - center[0];
            let y = v.pos[1] - center[1];
            v.pos[0] = center[0] + (x * cos - y * sin) * zoom;
            v.pos[1] = center[1] + (x * sin + y * cos) * zoom;
        }
    });
}

pub(super) fn layer(game: &Game<'_>, layer: &str, vertices: &mut [HudVertex]) {
    if vertices.is_empty() || !game.native_on("gui_tween") { return; }
    STATE.with_borrow_mut(|s| {
        let now = s.clock.elapsed().as_secs_f32() * 20.;
        let index = match layer {
            "minecraft:selected_item_name" if enabled(game, "items") => {
                let (dy, alpha) = s.hotbar.name(now, &s.config.hud);
                return fade(vertices, alpha, dy);
            }
            "minecraft:chat" if enabled(game, "chat") => 0,
            "minecraft:boss_overlay" => 1,
            "minecraft:effects" => 2,
            "minecraft:scoreboard_sidebar" => 3,
            "minecraft:vehicle_health" => 4,
            "minecraft:contextual_info_bar" => 5,
            "minecraft:player_health" => 6,
            "minecraft:overlay_message" => 7,
            "minecraft:title" => 8,
            "minecraft:subtitle_overlay" => 9,
            "minecraft:tab_list" => 10,
            _ => return,
        };
        if index != 0 && !enabled(game, "hud") { return; }
        let (last, start) = &mut s.layers[index];
        if now - *last > 12. { *start = now; }
        *last = now;
        let t = ((now - *start) / 4.).clamp(0., 1.);
        if t < 1. {
            let f = gui_tween_core::ease::Ease::OutCubic.apply(t);
            fade(vertices, 0.3 + 0.7 * f, (1. - f) * if matches!(index, 0 | 4..=7 | 9) { 6. } else { -6. });
        }
    });
}
