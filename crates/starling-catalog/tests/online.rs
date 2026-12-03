//! Horizon PE: the catalog against Modrinth itself, as the iOS Catalog uses it. Ignored: it needs
//! the network. `HORIZON_TEST_CATALOG_PACKS` names the resource packs to find and install, and
//! `HORIZON_TEST_CATALOG_SHADERS` the shader packs (search words, comma separated; Patrix 32x and
//! Eclipse by default), each with "every version" off and on, as the Catalog's toggle has it.
//! `.github/workflows/pack-probe.yml` runs it.
use starling_catalog::{install, search, Done, Shelf};

fn try_shelf(shelf: Shelf, wanted: &str, done: Done, folder: &str, failed: &mut Vec<String>) {
    for words in wanted.split(',').map(str::trim).filter(|w| !w.is_empty()) {
        for everything in [false, true] {
            let found = match search(shelf, words, everything, 0, 20) {
                Ok(found) => found,
                Err(e) => {
                    failed.push(format!("{words} (everything={everything}): search: {e}"));
                    continue;
                }
            };
            let names: Vec<_> = found.iter().take(5).map(|p| &p.slug).collect();
            println!("{words} (everything={everything}): {names:?}");
            let Some(project) = found.first() else {
                failed.push(format!("{words} (everything={everything}): nothing found"));
                continue;
            };
            println!("  caution: {:?}", starling_catalog::caution(project));
            let home = std::env::temp_dir().join(format!("catalog-{}-{everything}", project.slug));
            let _ = std::fs::remove_dir_all(&home);
            std::fs::create_dir_all(&home).unwrap();
            let began = std::time::Instant::now();
            match install(project, everything, &home, &|_, _| {}) {
                Ok(got) => {
                    assert_eq!(got, done);
                    let mut files = Vec::new();
                    for entry in std::fs::read_dir(home.join(folder)).unwrap() {
                        let entry = entry.unwrap();
                        let kib = entry.metadata().map_or(0, |m| m.len()) >> 10;
                        files.push(format!("{:?} ({kib} KiB)", entry.file_name()));
                    }
                    println!("  installed in {:?}: {files:?}", began.elapsed());
                }
                Err(e) => failed.push(format!(
                    "{} (everything={everything}): install: {e}",
                    project.title
                )),
            }
        }
    }
}

#[test]
#[ignore]
fn packs_install_from_the_catalog() {
    let packs = std::env::var("HORIZON_TEST_CATALOG_PACKS").unwrap_or_else(|_| "patrix".into());
    let shaders =
        std::env::var("HORIZON_TEST_CATALOG_SHADERS").unwrap_or_else(|_| "eclipse".into());
    let mut failed = Vec::new();
    let resource = (Done::ResourcePack, "resourcepacks");
    try_shelf(
        Shelf::ResourcePacks,
        &packs,
        resource.0,
        resource.1,
        &mut failed,
    );
    let shader = (Done::ShaderPack, "shaderpacks");
    try_shelf(
        Shelf::ShaderPacks,
        &shaders,
        shader.0,
        shader.1,
        &mut failed,
    );
    assert!(failed.is_empty(), "{failed:#?}");
}
