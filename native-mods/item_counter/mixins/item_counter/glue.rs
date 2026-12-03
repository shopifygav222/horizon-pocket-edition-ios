// Item Counter in the game: how many of the items a fight or a trip runs on the player carries
// (arrows, totems, ender pearls, golden apples, rockets, wind charges) and how many of the held
// item there are in all, each with its icon, in a corner. In the spirit of Inventory HUD+, Item
// Counter and Totem Counter on Modrinth. Written anew for Horizon PE.
use super::Game;
use horizon_client::extras::Corner;
use horizon_client::extras_hud::Corners;
use horizon_client::hud::HudBatch;
use horizon_client::mod_api::NativeMod;
use std::sync::Mutex;

pub(super) const ID: &str = "item_counter";
const NAME: &str = "Item Counter";
const VERSION: &str = "1.0.0";
const BACKGROUND: u32 = 0x7800_0000;
const INK: u32 = 0xFFFF_FFFF;
const LOW_INK: u32 = 0xFFFF_5555;
const ROW: f32 = 18.0;

/// What is counted: a row each, its icon the first item, every item of it added up, red below
/// the number given.
struct Group {
    items: &'static [&'static str],
    low: u32,
}

const GROUPS: [Group; 6] = [
    Group {
        items: &["minecraft:arrow", "minecraft:spectral_arrow", "minecraft:tipped_arrow"],
        low: 16,
    },
    Group { items: &["minecraft:totem_of_undying"], low: 1 },
    Group { items: &["minecraft:ender_pearl"], low: 2 },
    Group { items: &["minecraft:golden_apple", "minecraft:enchanted_golden_apple"], low: 2 },
    Group { items: &["minecraft:firework_rocket"], low: 8 },
    Group { items: &["minecraft:wind_charge"], low: 4 },
];

// ---- settings -----------------------------------------------------------------------

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) struct Settings {
    /// The box on screen.
    pub hud: bool,
    /// 0 top left, 1 top right, 2 bottom left, 3 bottom right.
    pub corner: u8,
    /// The held item's total, when it is not one of the groups.
    pub held: bool,
    /// Rows of none carried too, greyed.
    pub zeros: bool,
    /// Each group on or off (bit `i` for `GROUPS[i]`).
    pub groups: u8,
}

impl Default for Settings {
    fn default() -> Self {
        Self { hud: true, corner: 1, held: true, zeros: false, groups: 0b11_1111 }
    }
}

static SETTINGS: Mutex<Option<Settings>> = Mutex::new(None);

fn flag(game: &Game<'_>, key: &str, default: bool) -> bool {
    game.native_setting(ID, key).map_or(default, |v| v.trim() != "false")
}

fn number(game: &Game<'_>, key: &str, most: u8, default: u8) -> u8 {
    game.native_setting(ID, key)
        .and_then(|v| v.trim().parse::<u8>().ok())
        .filter(|v| *v <= most)
        .unwrap_or(default)
}

pub(super) fn settings(game: &Game<'_>) -> Settings {
    let mut kept = SETTINGS.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(s) = *kept {
        return s;
    }
    let d = Settings::default();
    let s = Settings {
        hud: flag(game, "hud", d.hud),
        corner: number(game, "corner", 3, d.corner),
        held: flag(game, "held", d.held),
        zeros: flag(game, "zeros", d.zeros),
        groups: number(game, "groups", 0b11_1111, d.groups),
    };
    *kept = Some(s);
    s
}

fn store(game: &mut Game<'_>, s: Settings) {
    *SETTINGS.lock().unwrap_or_else(|e| e.into_inner()) = Some(s);
    let b = |v: bool| if v { "true" } else { "false" };
    game.native_set_setting(ID, "hud", b(s.hud));
    game.native_set_setting(ID, "corner", &s.corner.to_string());
    game.native_set_setting(ID, "held", b(s.held));
    game.native_set_setting(ID, "zeros", b(s.zeros));
    game.native_set_setting(ID, "groups", &s.groups.to_string());
}

fn vietnamese() -> bool {
    horizon_client::lang::code().to_ascii_lowercase().starts_with("vi")
}

fn corner(s: Settings) -> Corner {
    match s.corner {
        1 => Corner::TopRight,
        2 => Corner::BottomLeft,
        3 => Corner::BottomRight,
        _ => Corner::TopLeft,
    }
}

fn group_name(i: usize, vi: bool) -> &'static str {
    match (i, vi) {
        (0, false) => "Arrows",
        (1, false) => "Totems",
        (2, false) => "Ender pearls",
        (3, false) => "Golden apples",
        (4, false) => "Rockets",
        (5, false) => "Wind charges",
        (0, true) => "Mũi tên",
        (1, true) => "Vật tổ",
        (2, true) => "Ngọc Ender",
        (3, true) => "Táo vàng",
        (4, true) => "Pháo hoa",
        (5, true) => "Cầu gió",
        _ => "",
    }
}

// ---- counting -----------------------------------------------------------------------

/// How many of `items` the player carries: the inventory and the off hand.
fn count(game: &Game<'_>, items: &[&str]) -> u32 {
    game.inventory
        .iter()
        .flatten()
        .chain(game.offhand.as_ref())
        .filter(|stack| items.contains(&&*stack.item))
        .map(|stack| stack.count)
        .sum()
}

/// The box: a row for each group carried (or each, with `zeros`), then the held item's total.
pub(super) fn hud(game: &mut Game<'_>, batch: &mut HudBatch, corners: &mut Corners) {
    if !game.native_on(ID) {
        return;
    }
    let s = settings(game);
    if !s.hud || !game.native_corner_shown(corner(s)) || game.native_player().is_none() {
        return;
    }
    // (icon, number, ink)
    let mut rows: Vec<(String, String, u32)> = Vec::new();
    for (i, group) in GROUPS.iter().enumerate() {
        if s.groups & (1 << i) == 0 {
            continue;
        }
        let n = count(game, group.items);
        if n == 0 && !s.zeros {
            continue;
        }
        let ink = if n < group.low { LOW_INK } else { INK };
        rows.push((group.items[0].to_owned(), n.to_string(), ink));
    }
    if s.held {
        let held = game.inventory.get(game.selected).and_then(Option::as_ref);
        if let Some(stack) = held {
            let item: &str = &stack.item;
            let counted = GROUPS.iter().any(|g| g.items.contains(&item));
            if !counted {
                let n = count(game, &[item]);
                if n > 1 {
                    rows.push((item.to_owned(), n.to_string(), INK));
                }
            }
        }
    }
    if rows.is_empty() {
        return;
    }
    let text_w = rows
        .iter()
        .map(|(_, n, _)| game.native_text_width(n))
        .fold(0.0, f32::max);
    let w = 2.0 + 16.0 + 3.0 + text_w + 3.0;
    let h = ROW * rows.len() as f32 + 2.0;
    let (bx, by) = corners.place(corner(s), w, h);
    game.native_fill(batch, [bx, by, w, h], BACKGROUND);
    for (i, (icon, n, ink)) in rows.iter().enumerate() {
        let y = by + 1.0 + ROW * i as f32;
        game.native_item(batch, icon, [bx + 2.0, y + 1.0], 16.0);
        game.native_text(batch, n, [bx + 21.0, y + 5.0], *ink, true);
    }
}

// ---- the mod's row and page ---------------------------------------------------------

pub(super) fn list(mods: &mut Vec<NativeMod>) {
    let description = if vietnamese() {
        "Đếm vật phẩm: số mũi tên, vật tổ, ngọc Ender, táo vàng, pháo hoa và cầu gió bạn đang \
         mang, cùng tổng số của món đang cầm, kèm biểu tượng ở một góc màn hình; còn ít thì \
         hiện màu đỏ."
    } else {
        "How many arrows, totems, ender pearls, golden apples, rockets and wind charges the \
         player carries, and the held item's total, each with its icon in a corner; red when \
         running low."
    };
    mods.push(NativeMod {
        id: ID.into(),
        title: format!("{NAME} {VERSION}"),
        description: description.into(),
        keys: Vec::new(),
    });
}

fn corner_label(c: u8, vi: bool) -> &'static str {
    match (c, vi) {
        (1, false) => "Top right",
        (2, false) => "Bottom left",
        (3, false) => "Bottom right",
        (_, false) => "Top left",
        (1, true) => "Trên phải",
        (2, true) => "Dưới trái",
        (3, true) => "Dưới phải",
        (_, true) => "Trên trái",
    }
}

pub(super) fn page(game: &Game<'_>, mod_id: &str, labels: &mut Vec<String>) {
    if mod_id != ID {
        return;
    }
    let s = settings(game);
    let vi = vietnamese();
    let (on, off) = if vi { ("BẬT", "TẮT") } else { ("ON", "OFF") };
    let o = |v: bool| if v { on } else { off };
    if vi {
        labels.push(format!("Hiện trên màn hình: {}", o(s.hud)));
        labels.push(format!("Góc: {}", corner_label(s.corner, vi)));
        labels.push(format!("Tổng số món đang cầm: {}", o(s.held)));
        labels.push(format!("Hiện cả loại không có: {}", o(s.zeros)));
    } else {
        labels.push(format!("Show on screen: {}", o(s.hud)));
        labels.push(format!("Corner: {}", corner_label(s.corner, vi)));
        labels.push(format!("Held item's total: {}", o(s.held)));
        labels.push(format!("Show the ones at zero: {}", o(s.zeros)));
    }
    for i in 0..GROUPS.len() {
        labels.push(format!("{}: {}", group_name(i, vi), o(s.groups & (1 << i) != 0)));
    }
}

pub(super) fn page_click(game: &mut Game<'_>, mod_id: &str, button: usize) {
    if mod_id != ID {
        return;
    }
    let mut s = settings(game);
    match button {
        0 => s.hud = !s.hud,
        1 => s.corner = (s.corner + 1) % 4,
        2 => s.held = !s.held,
        3 => s.zeros = !s.zeros,
        b @ 4..=9 => s.groups ^= 1 << (b - 4),
        _ => return,
    }
    store(game, s);
}
