import json
import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from ci import publish_testsource, set_indev_version


class TestSourceUpdateTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        (self.root / "staging").mkdir()
        (self.root / "ipa").mkdir()
        root_patch = patch.object(publish_testsource, "ROOT", self.root)
        root_patch.start()
        self.addCleanup(root_patch.stop)

    def ipa(self, version, build):
        path = self.root / "staging" / "Telegram.ipa"
        info = {
            "CFBundleIdentifier": publish_testsource.BUNDLE_ID,
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "CFBundleShortVersionString": version,
            "CFBundleVersion": str(build),
            "MinimumOSVersion": "15.0",
        }
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("Payload/Telegram.app/Info.plist", plistlib.dumps(info))
        return path

    def publish(self, version, build):
        return publish_testsource.publish(self.ipa(version, build), "123", "a" * 40)

    def test_versions_increase_on_runs_and_retries(self):
        version = set_indev_version.indev_version
        self.assertNotEqual(version(137, 1), version(137, 2))
        self.assertLess(publish_testsource.version_key(version(137, 99)),
                        publish_testsource.version_key(version(138, 1)))
        with self.assertRaises(ValueError):
            version(137, 100)

    def test_updates_legacy_source_with_matching_ipa_version(self):
        self.publish("1.0.0", 220379931)
        version = set_indev_version.indev_version(138, 1)
        destination = self.publish(version, 220380000)
        latest = json.loads((self.root / "source.json").read_text())["apps"][0]["versions"][0]
        self.assertEqual(latest["version"], version)
        self.assertEqual(latest["buildVersion"], "220380000")
        self.assertTrue(destination.is_file())

    def test_rejects_same_marketing_version_and_downgrade(self):
        self.publish("1.0.13701", 200)
        for version, build in [("1.0.13701", 201), ("1.0.13699", 202), ("1.0.13801", 199)]:
            with self.assertRaises(ValueError):
                self.publish(version, build)
        latest = json.loads((self.root / "source.json").read_text())["apps"][0]["versions"][0]
        self.assertEqual(latest["version"], "1.0.13701")


if __name__ == "__main__":
    unittest.main()
