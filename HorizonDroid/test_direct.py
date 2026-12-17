import plistlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile
import direct


class DirectTest(unittest.TestCase):
    def test_direct(self):
        with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(Path(__file__).with_name('Direct03.zip')) as bundle:
            root = Path(tmp)
            src = direct.modify(bundle.read('ios/main.m').decode())
            self.assertIn('vc.pendingFrame = img;', src)
            self.assertNotIn('[self resumeCompiles];', src)
            self.assertIn('AoiApp install:apk', src)
            self.assertEqual(bundle.read('__main__.py'), Path(direct.__file__).read_bytes())
            ipa = root/'input.ipa'
            out = root/'out.ipa'
            (root/'ApkOnIphone').write_bytes(b'new')
            apk = root/'test.apk'
            apk.write_bytes(b'zip')
            with zipfile.ZipFile(ipa,'w') as z:
                z.writestr(direct.PLIST,plistlib.dumps({}))
                z.writestr(direct.ENTRY,b'old')
                z.writestr(direct.BASE+'ApkOnIphone',b'old')
            with patch.object(direct.build,'IPA',ipa), patch.object(direct,'OUT',out), patch.multiple(direct.zalith,NAME=apk,SIZE=3):
                direct.package(root,bundle.read('aoi.dex'))
            with zipfile.ZipFile(out) as z:
                self.assertEqual(z.read(direct.BASE+'Zalith.apk'),b'zip')
                self.assertEqual(z.read(direct.BASE+'ApkOnIphone'),b'new')
                self.assertEqual(plistlib.loads(z.read(direct.PLIST))['CFBundleIdentifier'],direct.ID)
