"""Read-only toolchain checks and opt-in resource staging for Starling."""
from pathlib import Path
import json, zipfile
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


API = 'https://api.github.com/repos/vetcuongje-boop/horizon-pocket-edition-ios'
BRANCH = 'arena/c8fdcd7a-horizon-pocket-edition-ios'


def fetch(path, raw=False):
    accept = 'application/vnd.github.raw+json' if raw else 'application/json'
    return subprocess.check_output(['curl', '-fsSL', '--max-time', '90',
        '--max-filesize', '33554432', '-H', 'Accept: '+accept, API+path])


def live(dest, selected=None, rows=None):
    if rows is None:
        rows = json.loads(fetch('/contents/mods/horizon?ref='+BRANCH))
    if not isinstance(rows, list):
        raise ValueError('Không đọc được danh mục GitHub')
    for row in rows:
        name, sha = row['name'], row['sha']
        if not re.fullmatch(r'[\w. -]+\.hmod', name) or not re.fullmatch('[a-f0-9]{40}', sha):
            continue
        folder = dest/sha
        target = folder/name
        if folder.is_symlink() or target.is_symlink():
            raise ValueError('Không dùng liên kết trong StarlingInbox')
        def matches(data):
            header = ('blob %d\0' % len(data)).encode()
            return len(data)==row['size'] and hashlib.sha1(header+data).hexdigest()==sha
        cached = target.is_file() and target.stat().st_size == row['size'] and matches(target.read_bytes())
        if selected is None:
            print('✓' if cached else '↓',name,sha[:8])
        elif name == selected:
            if not cached:
                data = fetch('/git/blobs/'+sha, raw=True)
                if not matches(data):
                    raise ValueError('Sai Git blob: '+name)
                folder.mkdir(exist_ok=True)
                with tempfile.TemporaryDirectory(dir=folder) as tmp:
                    file = Path(tmp)/name
                    file.write_bytes(data)
                    with zipfile.ZipFile(file) as z:
                        if sum(i.file_size for i in z.infolist()) > 128*1024**2 or z.testzip():
                            raise ValueError('Gói lỗi hoặc quá lớn')
                    file.replace(target)
            print('Nhập thủ công vào Starling:',target)
            return target
    if selected is not None:
        raise ValueError('Không tìm thấy HMOD: '+selected)


def update(dest, restore=False):
    current = Path('StarlingLive.zip')
    backup = Path('StarlingPrevious.zip')
    if current.is_symlink() or backup.is_symlink():
        raise ValueError('Không dùng liên kết cho bản cập nhật')
    with tempfile.TemporaryDirectory(dir='.') as tmp:
        pending = Path(tmp)/'next.zip'
        if restore:
            with zipfile.ZipFile(backup) as z:
                if z.testzip() or 'StarlingUI.json' not in z.namelist():
                    raise ValueError('Backup lỗi')
            shutil.copyfile(backup, pending)
        else:
            rev = json.loads(fetch('/commits/'+BRANCH))['sha']
            if not re.fullmatch('[a-f0-9]{40}', rev):
                raise ValueError('Sai commit')
            theme = fetch('/contents/PocketStudio/StarlingUI.json?ref='+rev, True)
            if len(theme)>4096 or json.loads(theme)['version'] != 1:
                raise ValueError('Sai Live UI')
            rows = json.loads(fetch('/contents/mods/horizon?ref='+rev))
            selected = sorted({p.name for p in dest.glob('*/*.hmod') if p.is_file() and not p.parent.is_symlink()})
            with zipfile.ZipFile(pending,'w') as z:
                z.writestr(zipfile.ZipInfo('StarlingUI.json'), theme)
                for name in selected:
                    path = live(dest, name, rows)
                    z.writestr(zipfile.ZipInfo(name), path.read_bytes())
        if current.exists():
            if current.read_bytes() == pending.read_bytes():
                print('Không có thay đổi')
                return
            old = Path(tmp)/'old.zip'
            shutil.copyfile(current, old)
            old.replace(backup)
        pending.replace(current)
    print('Giải nén StarlingLive.zip trong Files, nhập HMOD thủ công. UI cần IPA hỗ trợ.')


def smoke():
    check()
    if not shutil.which('rustc'):
        sys.exit('Thiếu rustc trong PATH. Chưa thể thử biên dịch.')
    with tempfile.TemporaryDirectory(dir='.') as tmp:
        subprocess.run(['rustc','--edition=2024','--target=aarch64-apple-ios',
                        '--crate-type=lib','--emit=obj','-o','probe.o','-'],
                       input=b'pub fn probe() -> String { String::from("iOS") }',
                       cwd=tmp,check=True,timeout=60)
        if (Path(tmp)/'probe.o').read_bytes()[:8] != bytes.fromhex('cffaedfe0c000001'):
            raise ValueError('Không phải Mach-O arm64')
        print('Rust → object arm64 OK. Chưa link hay build game.')


if __name__=='__main__':
    args=sys.argv[1:]
    try:
        if not args:
            check()
        elif args==['smoke']:
            smoke()
        elif args in (['stage'], ['update'], ['restore']) or (args[0]=='live' and len(args)<=2):
            dest=Path('StarlingInbox')
            if dest.is_symlink():
                sys.exit('StarlingInbox không được là liên kết')
            dest.mkdir(exist_ok=True)
            if args[0] in ('update','restore'):
                update(dest, args[0]=='restore')
            elif args[0]=='live':
                live(dest,*args[1:])
            else:
                repo=Path('../horizon-pocket-edition-ios')
                if not (repo/'mods/horizon').is_dir():
                    sys.exit('Thiếu mods/horizon cạnh PocketStudio')
                stage(repo,dest)
        else:
            sys.exit('check.py [live [tên.hmod] | update | restore | stage | smoke]')
    except (KeyError,TypeError,ValueError,OSError,subprocess.SubprocessError,zipfile.BadZipFile) as exc:
        sys.exit(str(exc))
