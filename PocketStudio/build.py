import os, sys, shutil, subprocess, tempfile, plistlib, zipfile, struct
from pathlib import Path


def build(work, sdks):
    prefix = Path(sys.executable).parent
    os.environ["PATH"] = str(prefix) + ":" + os.environ.get("PATH", "") + ":/usr/bin:/bin:/var/jb/usr/bin"
    clang = shutil.which('clang') or shutil.which('clang-14')
    if not clang:
        raise ValueError('Không thấy Clang trong môi trường app')
    choices = sorted((d for d in sdks.glob('*') if (d/'System/Library/Frameworks/UIKit.framework/Headers/UIKit.h').is_file() and 'simulator' not in d.name.lower()), reverse=True)
    if not choices:
        raise ValueError('Không thấy SDK iPhoneOS có UIKit tại '+str(sdks))
    sdk = choices[0]
    print('SDK:',sdk.name,'· arm64 · iOS 16.0')
    work = work.absolute()
    with tempfile.TemporaryDirectory(dir=work) as temp:
        root = Path(temp)
        app = root/'Payload'/'PocketDemo.app'
        app.mkdir(parents=True)
        exe = app/'PocketDemo'
        plist = dict(CFBundleExecutable=exe.name, CFBundleIdentifier='vn.starling.pocketdemo', CFBundleName=exe.name, CFBundleDisplayName='Pocket Demo', CFBundlePackageType='APPL', CFBundleVersion='1',CFBundleShortVersionString='1.0', MinimumOSVersion='16.0', UIDeviceFamily=[1], UILaunchScreen={}, LSRequiresIPhoneOS=True, CFBundleSupportedPlatforms=['iPhoneOS'])
        (app/'Info.plist').write_bytes(plistlib.dumps(plist))
        cmd=[clang,'-target','arm64-apple-ios16.0','-isysroot',str(sdk),'-fobjc-arc','-fblocks','-framework','UIKit','-framework','Foundation',str(work/'main.m'),'-o',str(exe)]
        subprocess.run(cmd,check=True,timeout=90)
        if struct.unpack('<4I',exe.read_bytes()[:16])[0:2] != (0xfeedfacf,0x100000c) or struct.unpack_from('<I',exe.read_bytes(),12)[0]!=2:
            raise ValueError('Đầu ra không phải executable Mach-O arm64')
        out = root/'PocketDemo.ipa'
        with zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED) as z:
            for f in app.iterdir(): z.write(f, f.relative_to(root))
        with zipfile.ZipFile(out) as z:
            if z.testzip(): raise ValueError('IPA lỗi CRC')
        out.replace(work/out.name)
        print('Đã tạo PocketDemo.ipa · Cần ký phù hợp để cài đặt.')

if __name__=='__main__':
    try: build(Path(sys.argv[1]),Path(sys.argv[2]))
    except Exception as e: print('Lỗi:',e);sys.exit(1)
