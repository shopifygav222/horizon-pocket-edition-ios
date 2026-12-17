"""LiquidAPK 0.74.131 local patch. Retain the original IPA and app identity."""
import hashlib
from pathlib import Path
import shutil
import sys
import tempfile
import zipfile

from build import IPA, fetch

ENTRY = 'Payload/ApkOnIphone.app/aroot/data/local/tmp/aoi.dex'
DEX_HASH = 'ad58fd69ba90b25ca21f1fb88fd295d237e464f25b94d4ee31bb73b92039770a'


def patch(source, target, dex):
    if target.exists() or target.is_symlink():
        raise ValueError('Đổi tên IPA đầu ra cũ trước khi chạy lại')
    if hashlib.sha256(dex).hexdigest() != DEX_HASH:
        raise ValueError('Sai SHA256 DEX')
    with tempfile.TemporaryDirectory(dir=target.parent) as work:
        temp = Path(work)/target.name
        with zipfile.ZipFile(source) as src, zipfile.ZipFile(temp,'w') as out:
            if src.namelist().count(ENTRY) != 1:
                raise ValueError('Không tìm thấy đúng một aoi.dex')
            for item in src.infolist():
                if item.filename == ENTRY:
                    out.writestr(item, dex)
                elif '/_CodeSignature/' not in item.filename:
                    with src.open(item) as inp, out.open(item,'w') as dest:
                        shutil.copyfileobj(inp,dest,524288)
        with zipfile.ZipFile(temp) as check:
            if check.testzip() or check.read(ENTRY) != dex:
                raise ValueError('Lỗi kiểm tra IPA')
        temp.rename(target)


if __name__ == '__main__':
    with zipfile.ZipFile(sys.argv[0]) as bundle:
        dex = bundle.read('aoi.dex')
    fetch()
    print('Đang đóng gói, giữ lại IPA gốc…', flush=True)
    patch(IPA, Path('LiquidAPK-ZalithFix.ipa'), dex)
    print('LiquidAPK-ZalithFix.ipa · CRC OK · chưa cài')
