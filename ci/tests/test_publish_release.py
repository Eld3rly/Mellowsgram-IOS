import json
import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from ci import publish_release


class ReleasePublisherTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        (self.root / "staging").mkdir()
        (self.root / "ipa").mkdir()
        self.root_patch = patch.object(publish_release, "ROOT", self.root)
        self.root_patch.start()
        self.addCleanup(self.root_patch.stop)

    def ipa(self, version="1.0.0"):
        staged = self.root / "staging" / "Telegram.ipa"
        info = {
            "CFBundleIdentifier": "com.mellowsgram.ios",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "CFBundleShortVersionString": version,
            "CFBundleVersion": "10111",
            "MinimumOSVersion": "13.0",
        }
        with zipfile.ZipFile(staged, "w") as archive:
            archive.writestr("Payload/Telegram.app/Info.plist", plistlib.dumps(info))
        return staged

    def test_publishes_only_matching_tagged_ipa(self):
        destination = publish_release.publish(self.ipa(), "v1.0.0", "123", "a" * 40)
        source = json.loads((self.root / "source.json").read_text())
        self.assertTrue(destination.is_file())
        self.assertEqual(source["apps"][0]["versions"][0]["version"], "1.0.0")
        self.assertEqual(source["apps"][0]["versions"][0]["downloadURL"],
                         "https://source.mellowsgram.cc/ipa/Mellowsgram-1.0.0-10111.ipa")
        self.assertEqual(source["subtitle"], publish_release.SOURCE_SUBTITLE)
        self.assertEqual(source["apps"][0]["localizedDescription"], publish_release.APP_DESCRIPTION)
        self.assertEqual(source["apps"][0]["versions"][0]["localizedDescription"],
                         publish_release.version_description("1.0.0"))
        self.assertNotIn("indev", json.dumps(source))

    def test_rejects_ipa_with_other_version(self):
        with self.assertRaisesRegex(ValueError, "does not match"):
            publish_release.publish(self.ipa("13.5"), "v1.0.0", "123", "a" * 40)
        self.assertFalse((self.root / "source.json").exists())

    def test_rerun_with_identical_ipa_is_safe(self):
        first = publish_release.publish(self.ipa(), "v1.0.0", "123", "a" * 40)
        second = publish_release.publish(self.ipa(), "v1.0.0", "123", "a" * 40)
        self.assertEqual(first, second)
        self.assertEqual(len(json.loads((self.root / "source.json").read_text())["apps"][0]["versions"]), 1)

    def test_refresh_description_preserves_published_release(self):
        destination = publish_release.publish(self.ipa(), "v1.0.0", "123", "a" * 40)
        source_path = self.root / "source.json"
        source = json.loads(source_path.read_text(encoding="utf-8"))
        original_release = source["apps"][0]["versions"][0].copy()
        source["subtitle"] = "Old source subtitle"
        source["description"] = "Old source description"
        source["apps"][0]["localizedDescription"] = "Old app description"
        source["apps"][0]["versions"][0]["localizedDescription"] = (
            "Mellowsgram v1.0.0 release from commit aaaaaaaaaaaa (Actions run 123)."
        )
        source_path.write_text(json.dumps(source), encoding="utf-8")

        publish_release.refresh_description()

        refreshed = json.loads(source_path.read_text(encoding="utf-8"))
        self.assertEqual(refreshed["subtitle"], publish_release.SOURCE_SUBTITLE)
        self.assertEqual(refreshed["description"], publish_release.SOURCE_DESCRIPTION)
        self.assertEqual(refreshed["apps"][0]["localizedDescription"], publish_release.APP_DESCRIPTION)
        self.assertIn("32 аккаунтов", refreshed["apps"][0]["localizedDescription"])
        release = refreshed["apps"][0]["versions"][0]
        self.assertEqual(release["localizedDescription"], publish_release.version_description("1.0.0"))
        for field in ("version", "buildVersion", "downloadURL", "size", "date"):
            self.assertEqual(release[field], original_release[field])
        self.assertTrue(destination.is_file())


if __name__ == "__main__":
    unittest.main()
