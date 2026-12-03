// The mod's row in Options > Mods.
fn item_counter_list(mods: &mut Vec<crate::game::native_hooks::NativeMod>) {
    crate::game::item_counter_glue::list(mods);
}
