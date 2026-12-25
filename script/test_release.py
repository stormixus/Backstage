import base64
import plistlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import release

class SettingsTests(unittest.TestCase):
    def test_binary_checks(self):
        info = dict(CFBundleIdentifier='fixture', CFBundleExecutable='Example', CFBundlePackageType='APPL')
        with tempfile.TemporaryDirectory() as temp:
            bundle = Path(temp)/"Example.app"
            binary = bundle/"Contents/MacOS/Example"
            binary.parent.mkdir(parents=True)
            def check():
                return release.check_binary(bundle, info, 'fixture', 'Example', 'APPL')
            with self.assertRaises(ValueError):
                check()
            binary.symlink_to('/usr/bin/true')
            with self.assertRaises(ValueError):
                check()
            binary.unlink()
            binary.write_bytes(b'fixture')
            binary.chmod(0o755)
            self.assertEqual(check(), binary)
            info['CFBundleExecutable'] = 'Other'
            with self.assertRaises(ValueError):
                check()

    def test_invalid_configuration(self):
        feed = 'https://updates.unit-fixture.org/appcast.xml'
        key = base64.b64encode(bytes([1])*32).decode()
        for bad in ['', 'https://example.org/file', 'http://a.b/file',
                    'https://user@a.b/file',feed+'?token',feed+'#abc', 'https://a.b:65536/file']:
            with self.assertRaises(ValueError):
                release.check_feed(bad, key)
        for bad in ['', 'invalid', base64.b64encode(bytes(32)), base64.b64encode(bytes(31))]:
            with self.assertRaises(ValueError):
                release.check_feed(feed, bad)

    def test_local_and_configured(self):
        with tempfile.TemporaryDirectory() as temp:
            p = Path(temp)/'Info.plist'
            basic = dict(CFBundleVersion='2')
            p.write_bytes(plistlib.dumps(basic))
            with patch.dict('os.environ', {}, clear=True):
                release.configure(p)
            self.assertEqual(plistlib.loads(p.read_bytes()),basic)
            with patch.dict('os.environ', dict(BACKSTAGE_FEED_URL='https://updates.unit-fixture.org/feed.xml',
                                              BACKSTAGE_PUBLIC_KEY=base64.b64encode(bytes([1])*32).decode())):
                release.configure(p)
            doc = plistlib.loads(p.read_bytes())
            self.assertFalse(doc['SUEnableAutomaticChecks'])
            self.assertFalse(doc['SUAutomaticallyUpdate'])
            for flag in ('SURequireSignedFeed','SURequireFeedBundleIdentifier','SUVerifyUpdateBeforeExtraction'):
                self.assertTrue(doc[flag])
            self.assertEqual(doc['CFBundleVersion'],'2')

if __name__ == '__main__':
    unittest.main()
