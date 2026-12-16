"""Package the local Filza copy only. Never modify the installed app or sign code."""
import os
import plistlib
import stat
import tempfile
import zipfile
from pathlib import Path


def pack():
    app = Path('HorizonPE.app')
    output = Path('Starling-Local.ipa')
    if app.is_symlink() or not app.is_dir() or os.path.lexists(output):
        raise ValueError('Cần bản sao HorizonPE.app và tên Starling-Local.ipa còn trống')
    files = []
    def fail(error):
        raise error
    for root, dirs, names in os.walk(app, onerror=fail):
        for name in sorted(dirs + names):
            path = Path(root)/name
            mode = path.lstat().st_mode
            if not (stat.S_ISDIR(mode) or stat.S_ISREG(mode)):
                raise ValueError('Không đóng gói liên kết hoặc file đặc biệt: '+str(path))
            files.append(path)
    info = plistlib.loads((app/'Info.plist').read_bytes())
    if info.get('CFBundleIdentifier') != 'starling.ios.vetcuongje' or info.get('CFBundleExecutable') != 'HorizonPE':
        raise ValueError('Sai bundle Starling: '+str(info.get('CFBundleIdentifier')))
    exe = app/'HorizonPE'
    if not exe.stat().st_mode & 0o111:
        raise ValueError('HorizonPE thiếu quyền thực thi')
    print('Starling', info.get('CFBundleShortVersionString'), '· build', info.get('CFBundleVersion'), flush=True)
    with tempfile.TemporaryDirectory(dir='.') as tmp:
        ipa = Path(tmp)/'local.ipa'
        with zipfile.ZipFile(ipa, 'x', zipfile.ZIP_DEFLATED, compresslevel=1, strict_timestamps=False) as z:
            for path in files:
                z.write(path, 'Payload/'+str(path))
        with zipfile.ZipFile(ipa) as z:
            if z.testzip() or z.getinfo('Payload/'+str(exe)).file_size != exe.stat().st_size:
                raise ValueError('Kiểm tra IPA thất bại')
        if os.path.lexists(output):
            raise ValueError('Không ghi đè IPA')
        ipa.rename(output)
    print('CRC OK ·', output, '%.1f MiB' % (output.stat().st_size / 2**20))


if __name__ == '__main__':
    try:
        pack()
    except (OSError, ValueError, plistlib.InvalidFileException, zipfile.BadZipFile) as exc:
        raise SystemExit(str(exc))
