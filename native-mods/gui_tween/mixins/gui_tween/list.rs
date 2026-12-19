fn mobile_tween_list(mods: &mut Vec<horizon_client::mod_api::NativeMod>) {
    mods.push(horizon_client::mod_api::NativeMod {
        id: "gui_tween".into(),
        title: "GUI Tween • Mobile".into(),
        description: "Fade in windows without moving touch targets.".into(),
        keys: Vec::new(),
    });
}
