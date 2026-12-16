"""Explicit terminal handoff. Accept a single source file, never a shell script."""
import base64
import hashlib
import os
import plistlib
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path


def bridge(project, args):
    import build
    if len(args) != 2 or len(args[1]) > 90000:
        raise ValueError('Cần SHA256 và source base64 (tối đa 64 KiB)')
    source = base64.b64decode(args[1], validate=True)
    digest = hashlib.sha256(source).hexdigest()
    if not 0 < len(source) <= 65536 or digest != args[0] or b'\0' in source:
        raise ValueError('Bản nháp không hợp lệ hoặc bị cắt')
    source.decode('utf-8')
    work = Path(tempfile.mkdtemp(prefix='Bridge-', dir=project))
    (work/'main.m').write_bytes(source)
    print('Luros ·', work.name, digest[:12], flush=True)
    build.build(work, project.parent.parent/'SDKs')
    print(work/'PocketDemo.ipa')


def package(project, work):
    arch = subprocess.check_output(['dpkg', '--print-architecture'], text=True).strip()
    if arch != 'iphoneos-arm64e':
        raise ValueError('Chỉ đóng gói RootHide iphoneos-arm64e, máy báo '+arch)
    for tool in ['ldid', 'dpkg-deb']:
        if not shutil.which(tool):
            raise ValueError('Thiếu '+tool)
    root = work/'pkg'
    app = root/'Applications/HorizonStudioLab.app'
    app.mkdir(parents=True)
    with zipfile.ZipFile(work/'HorizonStudio.ipa') as z:
        for name in ['HorizonStudio','Info.plist','Guide.jpg','Icon60@2x.png','Icon60@3x.png']:
            (app/name).write_bytes(z.read('Payload/HorizonStudio.app/'+name))
    plist = app/'Info.plist'
    info = plistlib.loads(plist.read_bytes())
    info.update(CFBundleIdentifier='vn.starling.horizonstudiolab', CFBundleDisplayName='Horizon Lab')
    plist.write_bytes(plistlib.dumps(info))
    (app/'HorizonStudio').chmod(0o755)
    subprocess.run(['ldid','-S','HorizonStudio'], cwd=app, check=True)
    control = root/'DEBIAN'
    control.mkdir()
    (control/'control').write_text('Package: vn.starling.horizonstudiolab\nName: Horizon Lab\n'
        'Version: 0.5.1\nArchitecture: iphoneos-arm64e\nMaintainer: Horizon Studio\n'
        'Section: Applications\nDescription: Experimental native editor and Luros handoff\n')
    subprocess.run(['dpkg-deb','--root-owner-group','-Zgzip','--build','pkg','HorizonLab.deb'],cwd=work,check=True)
    (work/'HorizonLab.deb').replace(project/'HorizonLab.deb')
    print('HorizonLab.deb · chưa cài')
