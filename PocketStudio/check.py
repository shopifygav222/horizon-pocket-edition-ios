"""Read-only toolchain checks and opt-in resource staging for Starling."""
from pathlib import Path
import subprocess, shutil, sys, hashlib, tempfile, re


def check():
    for name in ('clang','cargo','rustc','xcodebuild','cmake','git'):
        print(name, shutil.which(name) or '—')
    if shutil.which('rustc'):
        try:
            version = subprocess.check_output(['rustc','--version'],text=True,timeout=12)
            print(version.strip(), '>=1.95:', tuple(map(int,version.split()[1].split('.')[:2])) >= (1,95))
            lib = subprocess.check_output(['rustc','--print','target-libdir','--target','aarch64-apple-ios'],text=True,timeout=12).strip()
            print('iOS std:',bool(lib and list(Path(lib).glob('libstd-*.rlib'))))
        except (OSError, subprocess.SubprocessError, ValueError, IndexError) as exc:
            print('Rust:',exc)


def stage(repo, dest):
    # Copy data only; do not update the checkout or inject code into an IPA.
    for path in sorted((repo/'mods/horizon').glob('*.hmod')):
        if path.is_symlink() or not path.is_file() or not re.fullmatch(r'[\w. -]+',path.name):
            continue
        with path.open('rb') as src, tempfile.TemporaryDirectory(dir=dest) as tmp:
            out=Path(tmp)/path.name
            h=hashlib.sha256()
            with out.open('wb') as f:
                for chunk in iter(lambda:src.read(1048576),b''):
                    h.update(chunk)
                    f.write(chunk)
            target=dest/h.hexdigest()/path.name
            if not target.exists():
                target.parent.mkdir(exist_ok=True)
                out.replace(target)
                print('Import:',path.name,h.hexdigest()[:10])


if __name__=='__main__':
    check()
    if sys.argv[1:]==['stage']:
        repo=Path('../horizon-pocket-edition-ios')
        if not (repo/'mods/horizon').is_dir():
            sys.exit('Thiếu mods/horizon cạnh PocketStudio')
        dest=Path('StarlingInbox')
        dest.mkdir(exist_ok=True)
        stage(repo,dest)
        print('StarlingInbox → nhập thủ công vào Starling. Chỉ mod tương thích.')
