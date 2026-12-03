//! Horizon PE: the catalog against Modrinth itself, as the iOS Catalog uses it. Ignored: it needs
//! the network. `HORIZON_TEST_CATALOG_PACKS` names the resource packs to find and install
//! (search words, comma separated; Patrix 32x by default), each with "every version" off and on,
//! as the Catalog's toggle has it. `.github/workflows/pack-probe.yml` runs it.
use starling_catalog::{install, search, Done, Shelf};

#[test]
#[ignore]
fn resource_packs_install_from_the_catalog() {
    let wanted = std::env::var("HORIZON_TEST_CATALOG_PACKS").unwrap_or_else(|_| "patrix".into());
    let mut failed = Vec::new();
    for words in wanted.split(',').map(str::trim).filter(|w| !w.is_empty()) {
        for everything in [false, true] {
            let found = match search(Shelf::ResourcePacks, words, everything, 0, 20) {
                Ok(found) => found,
                Err(e) => {
                    failed.push(format!("{words} (everything={everything}): search: {e}"));
                    continue;
                }
            };
            println!(
                "{words} (everything={everything}): {:?}",
                found.iter().map(|p| (&p.slug, &p.title)).collect::<Vec<_>>()
            );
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
                Ok(done) => {
                    assert_eq!(done, Done::ResourcePack);
                    let mut files = Vec::new();
                    for entry in std::fs::read_dir(home.join("resourcepacks")).unwrap() {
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
    assert!(failed.is_empty(), "{failed:#?}");
}
