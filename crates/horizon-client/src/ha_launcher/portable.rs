//! iOS import boundary. Only rewrite private staging files, never the picked file.
use horizon_mod_package::{Content, Manifest, Package, manifest::MANIFEST};
use std::{fs, io::Read, path::Path};

use crate::extras::local;

pub(super) const LOCAL_TOOLS: &[(u32,&str,&str)] = &[
    (local::COORDS_HUD,"Tọa độ XYZ","Coordinates"), (local::DAY_CLOCK,"Ngày và giờ trong game","Day clock"),
    (local::FPS_HUD,"Bộ đếm FPS","FPS counter"), (local::WAYMAP,"Bản đồ nhỏ","Minimap"),
    (local::ZOOM,"Thu phóng cảm ứng","Touch zoom"), (local::ARMOR_STATUS,"Độ bền giáp","Armour status"),
    (local::STATUS_EFFECT_HUD,"Hiệu ứng và thời gian còn lại","Status effects and timers"),
    (local::LOW_HEALTH_ALERT,"Cảnh báo máu thấp","Low health warning"),
    (local::DURABILITY_NOTIFIER,"Cảnh báo độ bền dưới 10%","Durability warning at 10%"),
    (local::APPLESKIN,"Đói và độ no","Hunger and saturation"),
    (local::DYNAMICLIGHTS,"Ánh sáng động","Dynamic lights"),
    (local::SMARTF3,"F3 thu gọn","Compact F3"),
    (local::LIGHT_OVERLAY,"Ánh sáng tại chân","Light at feet"),
    (local::BIOMECOMPASS,"Quần xã hiện tại","Current biome"),
    (local::DEATH_COORDS,"Vị trí chết gần nhất","Last death coordinates"),
    (local::ENCHANTMENTHINTS,"Gợi ý phù phép","Enchantment hints"),
    (local::SHULKER_PEEK,"Xem hộp Shulker theo ô","Shulker slot preview"),
    (local::TOGGLE_SPRINT,"Chạm để bật/tắt chạy","Touch sprint toggle"),
    (local::JADE,"Khối đang ngắm","Target block"),
    (local::BLOCK_COUNTER,"Khối đã đào trong phiên","Blocks mined this session"),
    (local::AUTO_TOOL,"Chọn công cụ khi đào","Auto tool"),
    (local::FOOTSTEPS,"Âm bước chân theo nhịp","Alternating footfalls"),
    (local::SOUND_PHYSICS,"Giảm âm khi có vật cản","Sound occlusion"),
    (local::LIVELY,"Nhịp tay góc nhìn thứ nhất","First-person hand motion"),
];

pub(super) const ADAPTERS: &[(&str,&str,u32)] = &[
    ("coords_hud","2.0.0",local::COORDS_HUD),
    ("day_clock","1.0.0",local::DAY_CLOCK),
    ("fps_hud","1.0.0",local::FPS_HUD),
    ("waymap","0.2.1",local::WAYMAP),
    ("zoom","2.0.0",local::ZOOM),
    ("zoomify","1.1.1",local::ZOOM),
    ("armor_status","1.0.0",local::ARMOR_STATUS),
    ("status_effect_hud","1.0.0",local::STATUS_EFFECT_HUD),
    ("low_health_alert","1.0.0",local::LOW_HEALTH_ALERT),
    ("durability_notifier","1.0.0",local::DURABILITY_NOTIFIER),
    ("appleskin","0.1.3",local::APPLESKIN),
    ("dynamiclights","1.0.3",local::DYNAMICLIGHTS),
    ("smartf3","0.1.0",local::SMARTF3),
    ("light_overlay","1.0.0",local::LIGHT_OVERLAY),
    ("biomecompass","0.2.2",local::BIOMECOMPASS),
    ("death_coords","1.0.0",local::DEATH_COORDS),
    ("enchantmenthints","0.1.0",local::ENCHANTMENTHINTS),
    ("shulker_peek","0.1.0",local::SHULKER_PEEK),
    ("toggle_sprint","1.0.1",local::TOGGLE_SPRINT),
    ("jade","26.3.8",local::JADE),
    ("block_counter","1.0.0",local::BLOCK_COUNTER),
    ("auto_tool","1.0.0",local::AUTO_TOOL),
    ("lively_hands","1.0.0",local::LIVELY),
    ("lively_hands","1.0.1",local::LIVELY),
    ("footsteps","1.0.0",local::FOOTSTEPS),
    ("sound_physics","1.1.0",local::SOUND_PHYSICS),
    ("classic_zoom","2.0.0",local::ZOOM),
];

pub(super) fn bundled() -> &'static [(String,String)] {
    static BUILT: std::sync::OnceLock<Vec<(String,String)>> = std::sync::OnceLock::new();
    BUILT.get_or_init(crate::game::ios_bundled_mods)
}

pub(crate) fn fallback(id: &str) -> Option<u32> {
    if bundled().iter().any(|(key,_)| key == id) {return None;}
    ADAPTERS.iter().find(|&&(key,_,_)|key == id).map(|row|row.2)
}

pub(crate) fn description(id: &str, vi: bool) -> Option<&'static str> {
    let mask = fallback(id)?;
    LOCAL_TOOLS.iter().find(|row|row.0 == mask).map(|row| if vi { row.1 } else { row.2 })
}

/// One switch per implementation, including aliases like Zoom and Zoomify.
pub(crate) fn switches() -> impl Iterator<Item=(&'static str,u32,&'static str)> {
    LOCAL_TOOLS.iter().filter_map(|&(mask,vi,_)| {
        let &(id,_,_) = ADAPTERS.iter().find(|&&(key,_,bit)| bit == mask && fallback(key).is_some())?;
        Some((id,mask,vi))
    })
}

pub(super) fn rows() -> &'static [(&'static str,&'static str,&'static str)] {
    static ROWS: std::sync::OnceLock<Vec<(&str,&str,&str)>> = std::sync::OnceLock::new();
    ROWS.get_or_init(|| {
        let mut rows:Vec<(&str,&str,&str)> = bundled().iter().map(|(id,v)| (id.as_str(),id.as_str(),v.as_str())).collect();
        for &(id,_,mask) in ADAPTERS {
            if rows.iter().any(|row|row.0 == id) {continue;}
            if let Some(&(_,vi,_)) = LOCAL_TOOLS.iter().find(|row|row.0 == mask) {
                rows.push((id,id,vi));
            }
        }
        rows.sort_by_key(|row|row.0);
        rows
    })
}

pub(super) fn available(id: &str) -> bool {
    bundled().iter().any(|(key,_)| key == id) || ADAPTERS.iter().any(|&(key,_,_)| key == id)
}

/// Keep other settings (including third-party lines) intact. Serialize imports
/// from Files, URL and Installed; never modify the selected source archive.
pub(crate) fn set_tool(home: &Path, mask: u32, enabled: bool) -> Result<(),String> {
    static LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _guard = LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let path = home.join(crate::extras::FILE);
    let old = match fs::read_to_string(&path) {
        Ok(text) => text,
        Err(e) if e.kind()==std::io::ErrorKind::NotFound => String::new(),
        Err(e) => return Err(e.to_string()),
    };
    let bits = crate::extras::Extras::parse(&old).local_tools;
    let next = if enabled {bits | mask} else {bits & !mask};
    let mut text = String::new();
    for line in old.lines().filter(|l| !l.starts_with("iosLocalTools:")) {
        text.push_str(line);
        text.push('\n');
    }
    text.push_str(&format!("iosLocalTools:{next}\n"));
    fs::create_dir_all(home).map_err(|e|e.to_string())?;
    let tmp = home.join(".local-tools.part");
    let _ = fs::remove_file(&tmp);
    let mut file = fs::File::create_new(&tmp).map_err(|e|e.to_string())?;
    std::io::Write::write_all(&mut file,text.as_bytes()).and_then(|()|fs::rename(tmp,path)).map_err(|e|e.to_string())
}

fn enable(home: &Path,id: &str) -> Result<(),String> {
        let mut list = crate::mod_list::ModList::load(home);
        list.disabled.remove(id);
        list.enabled.insert(id.to_owned());
        fs::create_dir_all(home).map_err(|e|e.to_string())?;
        list.save(home);
        let saved = crate::mod_list::ModList::load(home);
        if !saved.enabled.contains(id) || saved.disabled.contains(id) {return Err("Cannot save mod selection".into());}
    Ok(())
}

/// Only opt in after a successful data-only install; do not grant capabilities.
pub(super) fn enable_content(path: &Path) -> Result<bool,String> {
    let package = Package::read(path)?;
    if package.is_native() || package.manifest.wasm.is_some() || !package.manifest.capabilities.is_empty() {
        return Ok(false);
    }
    let home = path.parent().and_then(Path::parent).ok_or("Invalid mod directory")?;
    enable(home,&package.manifest.id)?;
    Ok(true)
}

pub(super) fn activate(home: &Path, id: &str, version: Option<&str>) -> Result<u8,String> {
    if bundled().iter().any(|(key,v)| key == id && version.is_none_or(|want| want == v)) {
        enable(home,id)?;
        log::info!("[Mods] stage=selection route=bundled id={id} state=enabled apply=play");
        return Ok(8);
    }
    if let Some(&(_,_,mask)) = ADAPTERS.iter().find(|&&(key,v,_)| key == id && version.is_none_or(|want|want == v)) {
        set_tool(home,mask,true)?;
        log::info!("[Mods] stage=selection route=adapter id={id} state=enabled apply=play");
        return Ok(11);
    }
    Err(format!("{id}: chưa có bản tương thích trong ứng dụng này"))
}

pub(super) fn native_file(stage: &Path, home: &Path) -> Result<Option<u8>,String> {
    let Ok(bundle) = horizon_mod_package::index::native::Any::read(stage) else {return Ok(None)};
    let id = bundle.id();
    let version = bundle.version();
    let exact = bundled().iter().any(|(key,v)| key == id && v == version);
    if !exact && id == "punchy" && matches!(version,"0.1.5" | "0.1.9")
        && !bundled().iter().any(|(key,_)|key == id) && import_motion(home,stage,false) {
        set_tool(home,local::LIVELY,true)?;
        log::info!("[Mods] stage=import id=punchy version={version} route=animation-data apply=restart");
        return Ok(Some(3));
    }
    if !exact && let Some((_,installed)) = bundled().iter().find(|(key,_)|key == id) {
        log::warn!("[Mods] stage=import id={id} requested={version} bundled={installed} reason=version_mismatch");
        return Err(format!("{id}: gói {version} khác bản {installed} trong IPA. Bật bản tích hợp ở Horizon Mods."));
    }
    activate(home,id,Some(version)).map(Some).inspect_err(|_| {
        log::warn!("[Mods] stage=import id={id} version={version} reason=no_implementation action=check_Horizon_Mods");
    })
}

pub(super) fn import_motion(home: &std::path::Path, source: &std::path::Path, spa: bool) -> bool {
    static LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _guard = LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let folder = home.join("animations");
    let name = if spa { "smooth.jar" } else { "punchy-code.hnmod" };
    let limit = if spa { 16_u64 << 20 } else { 8_u64 << 20 };
    let Ok(input) = fs::File::open(source) else { return false };
    if fs::create_dir_all(&folder).is_err() { return false; }
    let tmp = folder.join(format!(".{name}.part"));
    let _ = fs::remove_file(&tmp);
    let Ok(mut output) = fs::File::create_new(&tmp) else { return false };
    let copied = std::io::copy(&mut input.take(limit + 1), &mut output);
    drop(output);
    let valid = copied.is_ok_and(|n| n <= limit) && if spa {
        crate::mobs::spa::valid_archive(&tmp)
    } else {
        crate::mobs::punchy_motion::valid_archive(&tmp)
    };
    if valid && fs::rename(&tmp, folder.join(name)).is_ok() { return true; }
    let _ = fs::remove_file(tmp);
    false
}

const LIMIT: u64 = 32 << 20;

/// One flat package, one enclosing directory, or an explicit portable payload
/// bundled alongside an Android/desktop implementation. No path is extracted.
fn payload<R: Read + std::io::Seek>(zip: &mut zip::ZipArchive<R>) -> Result<Option<Vec<u8>>, String> {
    if zip.len() > 4096 { return Err("Too many entries".into()); }
    let mut names = std::collections::BTreeSet::new();
    let mut wrapper = None;
    let mut fallback = None;
    for i in 0..zip.len() {
        let entry = zip.by_index(i).map_err(|e| e.to_string())?;
        let name = entry.name().map_err(|e| e.to_string())?.into_owned();
        if name.contains(['\\', '\0']) || name.starts_with('/')
            || name.trim_end_matches('/').split('/').any(|part| matches!(part,""|"."|".."))
            || !names.insert(name.clone()) { return Err("Invalid or duplicate archive path".into()); }
        if entry.is_dir() { continue; }
        let mode = entry.unix_mode().unwrap_or(0);
        if !matches!(mode & 0o170000, 0 | 0o100000) { return Err("Unsupported file type".into()); }
        if name == "ios/content.hmod" { fallback = Some(i); }
        if let Some((prefix, MANIFEST)) = name.split_once('/')
            && wrapper.replace(format!("{prefix}/")).is_some() {
            return Err("Multiple mod folders".into());
        }
    }
    let read = |entry: &mut dyn Read, limit: u64| -> Result<Vec<u8>, String> {
        let mut bytes = Vec::new();
        entry.take(limit+1).read_to_end(&mut bytes).map_err(|e| e.to_string())?;
        if bytes.len() as u64 > limit { return Err("Mod payload too large".into()); }
        Ok(bytes)
    };
    if let Some(i) = fallback {
        let mut entry = zip.by_index(i).map_err(|e| e.to_string())?;
        return read(&mut entry, LIMIT).map(Some);
    }
    if names.contains(MANIFEST) || names.contains("horizon-native.json") { return Ok(None); }
    let Some(prefix) = wrapper else { return Ok(None) };
    let mut remaining = LIMIT;
    let mut files = Vec::new();
    let mut manifest = None;
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i).map_err(|e| e.to_string())?;
        if entry.is_dir() { continue; }
        let name = entry.name().map_err(|e| e.to_string())?.into_owned();
        if name.starts_with("__MACOSX/") || name.ends_with(".DS_Store") { continue; }
        let file = name.strip_prefix(&prefix).ok_or("Unrelated files outside mod folder")?;
        if entry.unix_mode().unwrap_or(0) & 0o111 != 0 { return Err("Executable entry".into()); }
        let bytes = read(&mut entry, remaining.min(16 << 20))?;
        remaining -= bytes.len() as u64;
        if file == MANIFEST {
            manifest = Some(String::from_utf8(bytes).map_err(|e| e.to_string())?);
        } else { files.push((file.to_owned(),bytes)); }
    }
    let text = manifest.ok_or("Missing manifest")?;
    let parsed = Manifest::parse(&text)?;
    if parsed.native.is_some() || parsed.wasm.is_some() { return Err("Expected a data-only mod".into()); }
    let refs: Vec<_> = files.iter().map(|(n,b)| (n.as_str(),b.as_slice())).collect();
    Package::write_files(&text,&refs).map(Some)
}

pub(super) fn prepare(stage: &Path) -> Result<(),String> {
    let file = fs::File::open(stage).map_err(|e| e.to_string())?;
    if file.metadata().map_err(|e| e.to_string())?.len() > LIMIT { return Err("Mod exceeds 32 MiB".into()); }
    let mut zip = zip::ZipArchive::new(file).map_err(|e| e.to_string())?;
    if let Some(bytes) = payload(&mut zip)? {
        drop(zip);
        if bytes.len() as u64 > LIMIT { return Err("Mod exceeds 32 MiB".into()); }
        fs::write(stage, bytes).map_err(|e| e.to_string())?;
        validate_content(stage)?;
    }
    Ok(())
}

pub(super) fn validate_content(path: &Path) -> Result<String,String> {
    let package = Package::read(path)?;
    if package.is_native() || package.manifest.wasm.is_some() {
        return Err("This mod needs code. Supply ios/content.hmod or use a matching built-in mod.".into());
    }
    Content::read(path,&package.manifest)?;
    Ok(package.manifest.id)
}

/// Diamond's Mouse Tweaks module only registers buttons and calls the host.
/// Validate the settings protocol once before binding Rust inventory hooks.
pub(super) fn diamond(stage: &Path, home: &Path) -> Result<bool,String> {
    const KEYS: [&str;8] = ["mt_rmb","mt_wheel","mt_lmb_item","mt_lmb_shift",
        "mt_wheel_search_order","mt_wheel_scroll_direction","mt_scroll_item_scaling","mt_debug"];
    let file = fs::File::open(stage).map_err(|e| e.to_string())?;
    if file.metadata().map_err(|e| e.to_string())?.len() > LIMIT { return Err("Mod exceeds 32 MiB".into()); }
    let mut zip = zip::ZipArchive::new(file).map_err(|e| e.to_string())?;
    if zip.index_for_name("dmod.json").is_none() { return Ok(false); }
    let mut member = |name: &str, max: u64| -> Result<Vec<u8>,String> {
        let entry = zip.by_name(name).map_err(|e| e.to_string())?;
        let mut bytes = Vec::new();
        entry.take(max+1).read_to_end(&mut bytes).map_err(|e| e.to_string())?;
        if bytes.len() as u64 > max { return Err("Diamond entry too large".into()); }
        Ok(bytes)
    };
    let meta: serde_json::Value = serde_json::from_slice(&member("dmod.json",65536)?).map_err(|e| e.to_string())?;
    if meta["id"] != "mouse_tweaks" || meta["entry"] != "mod.wasm" {
        return Err("No native iOS adapter for this Diamond mod".into());
    }
    let module = member("mod.wasm",65536)?;
    let settings = meta["settings"].as_array().ok_or("Missing Diamond settings")?;
    if settings.len() != KEYS.len() { return Err("Invalid settings count".into()); }
    let mut bits = 0u8;
    for (i,key) in KEYS.iter().enumerate() {
        let item = settings.iter().find(|v| v["key"] == *key && v["type"] == "toggle").ok_or("Missing toggle")?;
        if item["default"].as_bool().ok_or("Invalid toggle")? { bits |= 1 << i; }
    }
    horizon_mod_package::diamond::mouse_profile(&module,&KEYS,bits)
        .ok_or("Unsupported Diamond settings protocol")?;
    // Preserve unrelated settings (including entries owned by third-party hooks).
    let path = home.join(crate::extras::FILE);
    let old = match fs::read_to_string(&path) {
        Ok(text) => text,
        Err(e) if e.kind()==std::io::ErrorKind::NotFound => String::new(),
        Err(e) => return Err(e.to_string()),
    };
    // Re-importing a known adapter must not reset the player’s custom toggles.
    let previous = crate::extras::Extras::parse(&old);
    let wheel = if let Some(saved) = previous.diamond_mouse {
        bits = saved;
        previous.mouse_tweaks_wheel
    } else { bits & 2 != 0 };
    let mut lines = String::new();
    for line in old.lines() {
        if !matches!(line.split(':').next().unwrap_or_default().trim(),"diamondMouse"|"mouseTweaks"|"mouseTweaksWheel") {
            lines.push_str(line);
            lines.push('\n');
        }
    }
    lines.push_str(&format!("mouseTweaks:true\nmouseTweaksWheel:{wheel}\ndiamondMouse:{bits}\n"));
    let tmp = home.join(".diamond-mouse.part");
    let mut output = fs::File::create_new(&tmp).map_err(|e| e.to_string())?;
    let result = std::io::Write::write_all(&mut output,lines.as_bytes()).and_then(|()| fs::rename(&tmp,path));
    if result.is_err() { let _ = fs::remove_file(tmp); }
    result.map_err(|e| e.to_string())?;
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Cursor, Write};
    fn adapt(entries: &[(&str,&[u8])]) -> Result<Option<Vec<u8>>,String> {
        let mut writer = zip::ZipWriter::new(Cursor::new(Vec::new()));
        for (name,data) in entries {
            writer.start_file(*name,zip::write::SimpleFileOptions::default()).unwrap();
            writer.write_all(data).unwrap();
        }
        let mut data = writer.finish().unwrap();
        data.set_position(0);
        payload(&mut zip::ZipArchive::new(data).unwrap())
    }
    #[test]
    fn wrapped_content_and_explicit_fallback() {
        let manifest = b"id='violet'\nname='Violet'\nversion='1'\napi='0.2'\ncapabilities=['registries']\n";
        let bytes = adapt(&[("violet/horizon-mod.toml",manifest)]).unwrap().unwrap();
        let inner = adapt(&[("ios/content.hmod",&bytes),("android/lib.so",b"ignored")]).unwrap().unwrap();
        assert_eq!(inner,bytes);
        assert!(adapt(&[("../ios/content.hmod",b"bad")]).is_err());
        assert!(adapt(&[("a/horizon-mod.toml",manifest),("b/horizon-mod.toml",manifest)]).is_err());
    }
}

#[cfg(test)]
mod switch_tests {
    use super::*;

    #[test]
    fn import_switches_are_idempotent_and_profile_local() {
        let home = std::env::temp_dir().join(format!("horizon-switch-{}",std::process::id()));
        fs::create_dir_all(&home).unwrap();
        let path = home.join(crate::extras::FILE);
        fs::write(&path,"external:keep\niosLocalTools:1\n").unwrap();
        for _ in 0..2 { set_tool(&home,local::LIVELY,true).unwrap(); }
        assert_eq!(crate::extras::Extras::load(&home).local_tools,1 | local::LIVELY);
        set_tool(&home,local::LIVELY,false).unwrap();
        assert_eq!(fs::read_to_string(&path).unwrap(),"external:keep\niosLocalTools:1\n");
        assert!(activate(&home,"actions_stuff_pe",Some("bad-version")).is_err());
        fs::remove_file(path).unwrap();
        fs::remove_dir(home).unwrap();
    }
}
