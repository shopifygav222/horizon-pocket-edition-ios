"""Luros Companion: fixed operations, no external command supplied by the panel."""
import base64, hashlib, io, json, os, platform, re, shutil, subprocess, sys, tempfile, zipfile
from pathlib import Path

ID = 'vn.starling.logbridge'
FILES = {'manifest.json','backend.js','panel.html','report.js','companion.js','center.js','__main__.py'}
URL = 'https://api.github.com/repos/vetcuongje-boop/horizon-pocket-edition-ios/releases/tags/luros-bridge-v'


def check(ok, msg):
    if not ok:
        raise ValueError(msg)


def manifest(folder):
    m = json.loads((folder/'manifest.json').read_text())
    check(m['id']==ID and m['main']=='backend.js' and not m.get('capabilities'), 'Sai plugin hoặc thay đổi quyền')
    check(re.fullmatch(r'\d+\.\d+\.\d+',m['version']), 'Sai phiên bản')
    return m['version']


def download(version, digest):
    check(re.fullmatch(r'\d+\.\d+\.\d+', version) and re.fullmatch('[a-f0-9]{64}',digest),'Thiếu phiên bản / SHA256')
    response = subprocess.check_output(['curl','-q','-fsS','--max-time','15','--max-filesize','262144',URL+version],timeout=18)
    release = json.loads(response)
    check(release['tag_name']=='luros-bridge-v'+version and not release['draft'],'Sai release')
    data = base64.b64decode(''.join(release['body'].split('BEGIN_ZIP')[1].split('END_ZIP')[0].split()),validate=True)
    check(hashlib.sha256(data).hexdigest()==digest,'SHA256 không khớp')
    return data


def extract(data, stage, version):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        check(len(z.namelist())==len(FILES) and set(z.namelist())==FILES,'Sai cấu trúc ZIP')
        check(sum(i.file_size for i in z.infolist())<512000,'ZIP quá lớn')
        for name in FILES:
            (stage/name).write_bytes(z.read(name))
    check(manifest(stage)==version,'Sai phiên bản bên trong ZIP')


def main(args):
    boot = sys.argv[0].endswith('.zip')
    target = Path('../../Plugins').resolve()/ID if boot else Path(__file__).absolute().parent
    check(target.name==ID and target.parent.name=='Plugins' and not target.is_symlink(),'Sai thư mục plugin')
    current = manifest(target)
    root = target.parent.parent
    store = root/'ArenaSnapshots'
    check(not store.is_symlink(),'Sai đường dẫn sao lưu')
    store.mkdir(mode=0o700,exist_ok=True)
    action = args[0]
    if action=='tools':
        print('PATH của Plugin Host · Python '+platform.python_version())
        for tool in ['git','curl','tar','clang','make','swift','cargo','rustc','java','gradle','cmake','ninja']:
            print(tool+': '+(shutil.which(tool) or 'Không thấy trong PATH'))
        return
    if action=='info':
        print(f'{platform.system()} {platform.release()} · {platform.machine()}\nPython {platform.python_version()} · Trống {shutil.disk_usage(root).free/2**30:.1f} GiB')
        for path in sorted(target.parent.glob('*/manifest.json')):
            try:
                m=json.loads(path.read_text());print(str(m['name'])[:70],str(m['version'])[:25])
            except (ValueError,KeyError,OSError,TypeError): pass
        for path in sorted(store.glob('snap-*/manifest.json')):
            print(path.parent.name,manifest(path.parent))
        return
    with (store/'lock').open('x') as lock:
        try:
            if action=='backup':
                dest=Path(tempfile.mkdtemp(dir=store,prefix='snap-'))
                try: shutil.copytree(target,dest,symlinks=True,dirs_exist_ok=True)
                except Exception:
                    shutil.rmtree(dest);raise
                print('Đã sao lưu:',dest.name);return
            with tempfile.TemporaryDirectory(dir=store) as work:
                stage=Path(work)/ID
                if action=='restore':
                    check(re.fullmatch('snap-[a-z0-9_]{8}',args[1]),'Sai mã sao lưu')
                    source=store/args[1]
                    check(not source.is_symlink() and not any(p.is_symlink() for p in source.rglob('*')),'Bản sao không hợp lệ')
                    manifest(source);shutil.copytree(source,stage)
                else:
                    if boot and action=='install':
                        version='0.5.3';data=Path(sys.argv[0]).read_bytes()
                    else:
                        check(action=='update','Sai thao tác');version=args[1];data=download(version,args[2])
                    check(tuple(map(int,version.split('.')))>tuple(map(int,current.split('.'))),'Không phải bản mới')
                    stage.mkdir();extract(data,stage,version)
                    for name in ['.storage.json','.plugin.log']:
                        src=target/name
                        if src.is_file() and not src.is_symlink(): shutil.copy2(src,stage/name)
                v=manifest(stage)
                dest=Path(tempfile.mkdtemp(dir=store,prefix='snap-'))
                target.rename(dest)
                try: stage.rename(target)
                except Exception:
                    dest.rename(target);raise
                print('OK',v,'· Backup:',dest.name,'· Tải lại tất cả plugin')
        finally: (store/'lock').unlink()

if __name__=='__main__':
    try: main(sys.argv[1:])
    except Exception as e: sys.exit(str(e))
