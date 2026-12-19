import pathlib
import tempfile
import unittest
from unittest.mock import patch

import ios_native_mods as mods


class AnimationProfiles(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = pathlib.Path(tmp.name) / 'native'

    def fetch(self, *ids):
        return mods.fetch({'projects': []}, self.out, ids)

    def test_exclusive(self):
        for other in ('punchy', 'lively_hands', 'actions_stuff_pe'):
            with self.assertRaisesRegex(SystemExit, 'Conflicting'):
                self.fetch('ans_beyond', other)
        with self.assertRaisesRegex(SystemExit, 'retired'):
            self.fetch('punchy_pe')

    def test_actions(self):
        self.fetch('ans_beyond')
        bundles = self.out / 'bundles'
        self.assertEqual(list(bundles.iterdir()), [bundles / 'ans_beyond'])
        self.assertTrue((bundles / 'ans_beyond/engine/src/lib.rs').exists())

    def test_no_punchy_fallback(self):
        with patch.object(mods, 'download', side_effect=mods.Refused('bad digest')) as get:
            self.assertEqual(self.fetch('punchy')['refused'][0]['why'], 'bad digest')
            self.assertIn('/v0.1.8/', get.call_args.args[0])
            self.assertFalse((self.out / 'bundles/punchy').exists())
