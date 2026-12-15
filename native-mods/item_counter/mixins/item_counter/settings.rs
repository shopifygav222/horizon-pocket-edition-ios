// The mod's page (Options > Mods > Item Counter).
fn item_counter_settings(
    game: &mut crate::game::Game<'_>,
    mod_id: &str,
    buttons: &mut Vec<String>,
) {
    crate::game::item_counter_glue::page(game, mod_id, buttons);
}
