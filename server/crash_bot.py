#!/usr/bin/env python3
"""Receive Mellowsgram crash ZIPs and forward validated reports to a private chat."""

import argparse
import io
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path


MAX_ARCHIVE_BYTES = 5 * 1024 * 1024
MAX_JSON_BYTES = 10 * 1024 * 1024
REPORT_NAME = re.compile(r"CrashReport-[0-9a-f]{12}\.zip\Z")
BUNDLE_ID = re.compile(r"com\.mellowsgram\.ios(?:\.[A-Z0-9]{10})?\Z")


class InvalidReport(ValueError):
    pass


class BotError(RuntimeError):
    pass


def validate_archive(data: bytes, filename: str) -> dict:
    """Check the app's archive shape and the MetricKit bundle identifier."""
    if not REPORT_NAME.fullmatch(filename) or len(data) > MAX_ARCHIVE_BYTES:
        raise InvalidReport("invalid archive name or size")
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            members = archive.infolist()
            if len(members) != 1 or members[0].filename != "crash.json":
                raise InvalidReport("unexpected archive contents")
            if members[0].file_size > MAX_JSON_BYTES:
                raise InvalidReport("diagnostic is too large")
            with archive.open(members[0]) as report:
                raw_diagnostic = report.read(MAX_JSON_BYTES + 1)
            if len(raw_diagnostic) > MAX_JSON_BYTES:
                raise InvalidReport("diagnostic is too large")
            diagnostic = json.loads(raw_diagnostic)
    except Exception as error:
        # ZIP decompression can raise errors beyond BadZipFile (for example,
        # zlib.error). A malformed upload must not stop the polling loop.
        raise InvalidReport("invalid crash diagnostic") from error
    if not isinstance(diagnostic, dict):
        raise InvalidReport("invalid crash diagnostic")
    metadata = diagnostic.get("diagnosticMetaData")
    if not isinstance(metadata, dict) or not BUNDLE_ID.fullmatch(str(metadata.get("bundleIdentifier", ""))):
        raise InvalidReport("not a Mellowsgram crash report")
    if not isinstance(metadata.get("appVersion"), str) or not isinstance(metadata.get("appBuildVersion"), str):
        raise InvalidReport("missing app version")
    if not isinstance(diagnostic.get("callStackTree"), dict) and diagnostic.get("isTestReport") is not True:
        raise InvalidReport("missing crash data")
    return metadata


class CrashBot:
    def __init__(self, token: str, target_chat_id: int, state_dir: Path):
        self.api_root = f"https://api.telegram.org/bot{token}/"
        self.file_root = f"https://api.telegram.org/file/bot{token}/"
        self.target_chat_id = target_chat_id
        self.state_dir = state_dir

    def api(self, method: str, payload: dict, timeout: int = 20):
        request = urllib.request.Request(
            self.api_root + method,
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                result = json.load(response)
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as error:
            raise BotError(f"Telegram API {method} request failed") from error
        if result.get("ok") is not True:
            raise BotError(f"Telegram API {method} rejected request")
        return result["result"]

    def download(self, file_id: str) -> bytes:
        file = self.api("getFile", {"file_id": file_id})
        path = file.get("file_path", "")
        if not isinstance(path, str) or not path or path.startswith("/") or ".." in path.split("/"):
            raise BotError("invalid Telegram file path")
        try:
            with urllib.request.urlopen(self.file_root + path, timeout=30) as response:
                data = response.read(MAX_ARCHIVE_BYTES + 1)
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            raise BotError("Telegram file download failed") from error
        if len(data) > MAX_ARCHIVE_BYTES:
            raise InvalidReport("archive is too large")
        return data

    def send(self, chat_id: int, text: str) -> None:
        self.api("sendMessage", {"chat_id": chat_id, "text": text})

    def handle(self, update: dict) -> None:
        message = update.get("message")
        if not isinstance(message, dict):
            return
        chat = message.get("chat", {})
        if chat.get("type") != "private":
            return
        chat_id = chat["id"]
        document = message.get("document")
        if not isinstance(document, dict):
            if str(message.get("text", "")).startswith("/start"):
                self.send(chat_id, "Отправьте ZIP-отчёт из раздела Crash Logs в Mellowsgram.")
            return
        filename = document.get("file_name", "")
        file_size = document.get("file_size")
        if not isinstance(filename, str) or not REPORT_NAME.fullmatch(filename) or not isinstance(file_size, int) or file_size > MAX_ARCHIVE_BYTES:
            self.send(chat_id, "Это не ZIP-отчёт Mellowsgram. Отправьте архив прямо из Crash Logs приложения.")
            return
        try:
            validate_archive(self.download(document["file_id"]), filename)
        except InvalidReport:
            self.send(chat_id, "Отчёт не принят: архив не содержит crash.json от Mellowsgram.")
            return
        self.api("forwardMessage", {
            "chat_id": self.target_chat_id,
            "from_chat_id": chat_id,
            "message_id": message["message_id"],
        })
        try:
            self.send(chat_id, "Краш-репорт принят. Спасибо!")
        except BotError:
            print(f"Could not acknowledge update {update['update_id']}", file=sys.stderr, flush=True)

    def run(self) -> None:
        self.state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        offset_file = self.state_dir / "offset"
        offset = int(offset_file.read_text()) if offset_file.exists() else 0
        while True:
            try:
                updates = self.api("getUpdates", {
                    "offset": offset,
                    "timeout": 30,
                    "allowed_updates": ["message"],
                }, timeout=40)
                for update in updates:
                    self.handle(update)
                    offset = update["update_id"] + 1
                    temporary = offset_file.with_suffix(".tmp")
                    temporary.write_text(str(offset))
                    os.replace(temporary, offset_file)
            except BotError as error:
                print(str(error), file=sys.stderr, flush=True)
                time.sleep(5)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-archive", type=Path, help="validate a local crash ZIP and exit")
    parser.add_argument("--check-api", action="store_true", help="verify bot and destination chat access")
    args = parser.parse_args()
    if args.check_archive:
        validate_archive(args.check_archive.read_bytes(), args.check_archive.name)
        print("Valid Mellowsgram crash report")
        return
    token = os.environ["MELLOWS_CRASH_BOT_TOKEN"]
    target_chat_id = int(os.environ["MELLOWS_CRASH_TARGET_CHAT_ID"])
    bot = CrashBot(token, target_chat_id, Path(os.environ.get("STATE_DIRECTORY", "/var/lib/mellowsgram-crash-bot")))
    if args.check_api:
        try:
            identity = bot.api("getMe", {})
            destination = bot.api("getChat", {"chat_id": target_chat_id})
            membership = bot.api("getChatMember", {"chat_id": target_chat_id, "user_id": identity["id"]})
        except BotError as error:
            print(str(error), file=sys.stderr)
            raise SystemExit(1) from None
        if identity.get("username") != "MellowsCrashBot" or membership.get("status") not in ("member", "administrator", "creator"):
            raise SystemExit("Bot identity or destination membership is incorrect")
        print(f"Bot @{identity['username']}; destination {destination['type']} {destination['id']}; membership {membership['status']}")
        return
    bot.run()


if __name__ == "__main__":
    main()
