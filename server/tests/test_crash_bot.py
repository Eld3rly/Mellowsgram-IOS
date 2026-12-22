import io
import json
import unittest
import zipfile

from pathlib import Path

from server.crash_bot import CrashBot, InvalidReport, validate_archive


def archive(bundle_id="com.mellowsgram.ios.ABCDE12345", filename="crash.json"):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as output:
        output.writestr(filename, json.dumps({
            "version": "1.0.0",
            "diagnosticMetaData": {
                "bundleIdentifier": bundle_id,
                "appVersion": "1.0.0",
                "appBuildVersion": "10111",
            },
            "callStackTree": {},
        }))
    return data.getvalue()


class CrashBotValidationTests(unittest.TestCase):
    def test_accepts_mellowsgram_report(self):
        self.assertEqual(validate_archive(archive(), "CrashReport-012345abcdef.zip")["appVersion"], "1.0.0")

    def test_rejects_regular_telegram_report(self):
        with self.assertRaises(InvalidReport):
            validate_archive(archive("ph.telegra.Telegraph"), "CrashReport-012345abcdef.zip")

    def test_rejects_invalid_filename_and_extra_files(self):
        with self.assertRaises(InvalidReport):
            validate_archive(archive(), "TelegramCrash.zip")
        with self.assertRaises(InvalidReport):
            validate_archive(archive(filename="../crash.json"), "CrashReport-012345abcdef.zip")
        with self.assertRaises(InvalidReport):
            validate_archive(b"broken ZIP", "CrashReport-012345abcdef.zip")

    def test_forwards_only_valid_mellowsgram_report_then_acknowledges(self):
        bot = CrashBot("dummy", -1005839542978, Path("/unused"))
        calls = []
        bot.api = lambda method, payload: calls.append((method, payload))
        bot.download = lambda file_id: archive()
        update = {"update_id": 1, "message": {
            "message_id": 7,
            "chat": {"id": 42, "type": "private"},
            "document": {"file_id": "file", "file_name": "CrashReport-012345abcdef.zip", "file_size": 300},
        }}
        bot.handle(update)
        self.assertEqual([method for method, _ in calls], ["forwardMessage", "sendMessage"])
        self.assertEqual(calls[0][1]["chat_id"], -1005839542978)
        self.assertEqual(calls[1][1]["chat_id"], 42)

        calls.clear()
        bot.download = lambda file_id: archive("ph.telegra.Telegraph")
        bot.handle(update)
        self.assertEqual([method for method, _ in calls], ["sendMessage"])


if __name__ == "__main__":
    unittest.main()
