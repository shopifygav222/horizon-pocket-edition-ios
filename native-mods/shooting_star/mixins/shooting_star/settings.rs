fn star_page(game: &mut crate::game::Game<'_>, mod_id: &str, buttons: &mut Vec<String>) {
    let _ = game;
    if mod_id == "shooting_star" {
        crate::game::shooting_star_mobile::buttons(buttons);
    }
}
