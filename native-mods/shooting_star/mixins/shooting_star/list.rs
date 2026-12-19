fn star_list(mods: &mut Vec<horizon_client::mod_api::NativeMod>) {
    mods.push(horizon_client::mod_api::NativeMod {
        id: "shooting_star".into(),
        title: "The Shooting Star • Mobile FX".into(),
        description: "Choose an effect in Settings, then return to the world. Visuals only.".into(),
        keys: Vec::new(),
    });
}
