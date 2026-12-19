import hashlib
import io
import tomllib
import unittest
from pathlib import Path
from unittest.mock import patch

from tools import ios_community as community
from tools import ios_native_sdk as sdk


class CommunityTests(unittest.TestCase):
    def test_reject_changed_archive_before_extraction(self):
        key = 'musica@1.16.0'
        with patch('urllib.request.urlopen', return_value=io.BytesIO(b'not upstream')):
            with self.assertRaisesRegex(ValueError, 'digest mismatch'):
                community.sdk_files(key, sdk.members)

    def test_musica_converts_only_pinned_source(self):
        key = 'musica@1.16.0'
        pin = dict(community.PINS[key])
        pin.update(size=3, sha256=hashlib.sha256(b'zip').hexdigest())
        prefix = 'show-the-lyrics-horizon-' + pin['commit'] + '/'
        files = {prefix + 'horizon-mod.toml': b'id = "musica"',
                 prefix + 'src/lib.rs': b'lib', prefix + '.github/test': b'ignore',
                 prefix + 'MiMusica.zip': b'ignore', 'wrong-root/src/lib.rs': b'bad'}
        with patch.dict(community.PINS, {key: pin}), patch(
                'urllib.request.urlopen', return_value=io.BytesIO(b'zip')):
            result = community.sdk_files(key, lambda _: files)
        self.assertEqual(set(result), {'src/lib.rs', 'horizon-mod.toml'})
        self.assertEqual(result['src/lib.rs'], b'lib')
        self.assertEqual(tomllib.loads(result['horizon-mod.toml'].decode())['native']['game'], '26.3')

    def test_mobile_helpers_exist(self):
        for name in ('gui_tween', 'shooting_star'):
            folder = Path(__file__).resolve().parents[1] / 'native-mods' / name / 'mixins' / name
            manifest = tomllib.loads((folder / 'horizon-mixin.toml').read_text())
            self.assertEqual(manifest['mod']['id'], name)
            for injection in manifest['injection']:
                self.assertTrue((folder / injection['helper']).is_file())
            for module in manifest['module']:
                self.assertTrue((folder / module['source']).is_file())
