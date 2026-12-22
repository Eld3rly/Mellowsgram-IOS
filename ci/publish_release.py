#!/usr/bin/env python3
"""Publish a tagged device IPA to the release-only Mellowsgram AltSource."""

import argparse
import datetime
import hashlib
import json
import os
import plistlib
import re
import tempfile
import zipfile
from pathlib import Path


ROOT = Path("/srv/mellowsgram-source")
BASE_URL = "https://source.mellowsgram.cc"
BUNDLE_ID = "com.mellowsgram.ios"
MAX_VERSIONS = 10
TAG = re.compile(r"v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\Z")


def version_key(release: dict) -> tuple[int, int, int]:
    match = TAG.fullmatch("v" + release["version"])
    if match is None:
        raise ValueError("invalid release version in source")
    return tuple(map(int, match.groups()))


def sha256(path: Path) -> bytes:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.digest()


def publish(staged_ipa: Path, tag: str, run_id: str, commit: str) -> Path:
    staged_ipa = staged_ipa.resolve(strict=True)
    if staged_ipa.parent != (ROOT / "staging").resolve():
        raise ValueError("IPA must be in the release source staging directory")
    tag_match = TAG.fullmatch(tag)
    if tag_match is None:
        raise ValueError("release requires a semantic version tag")
    if not re.fullmatch(r"[0-9]+", run_id) or not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError("invalid Actions provenance")

    with zipfile.ZipFile(staged_ipa) as archive:
        info = plistlib.loads(archive.read("Payload/Telegram.app/Info.plist"))
        damaged_member = archive.testzip()
        if damaged_member is not None:
            raise ValueError(f"damaged IPA member: {damaged_member}")
    if info.get("CFBundleIdentifier") != BUNDLE_ID or "iPhoneOS" not in info.get("CFBundleSupportedPlatforms", []):
        raise ValueError("unexpected bundle identifier or platform")

    version = str(info["CFBundleShortVersionString"])
    build = str(info["CFBundleVersion"])
    if version != tag[1:] or not re.fullmatch(r"[0-9]+", build):
        raise ValueError("IPA version does not match release tag")
    filename = f"Mellowsgram-{version}-{build}.ipa"
    destination = ROOT / "ipa" / filename
    if destination.exists() and sha256(staged_ipa) != sha256(destination):
        raise ValueError("release IPA already exists with different contents")

    source_path = ROOT / "source.json"
    if source_path.exists():
        source = json.loads(source_path.read_text(encoding="utf-8"))
    else:
        source = {
            "name": "Mellowsgram",
            "subtitle": "Release builds for iOS",
            "description": "Stable Mellowsgram releases for AltStore and SideStore.",
            "iconURL": f"{BASE_URL}/icon.png",
            "website": "https://github.com/Eld3rly/Mellowsgram-IOS",
            "tintColor": "#B99BE9",
            "apps": [],
            "news": [],
        }
    if source.get("name") != "Mellowsgram":
        raise ValueError("unexpected release source")
    apps = source.setdefault("apps", [])
    app = next((value for value in apps if value.get("bundleIdentifier") == BUNDLE_ID), None)
    if app is None:
        app = {"bundleIdentifier": BUNDLE_ID, "versions": []}
        apps.insert(0, app)
    privacy = {key: value for key, value in info.items() if key.endswith("UsageDescription") and isinstance(value, str)}
    app.update({
        "name": "Mellowsgram",
        "developerName": "Mellowsgram",
        "subtitle": "Telegram iOS client",
        "localizedDescription": "Mellowsgram release build. Install with AltStore or SideStore.",
        "iconURL": f"{BASE_URL}/icon.png",
        "tintColor": "#B99BE9",
        "category": "social",
        "appPermissions": {
            "entitlements": ["com.apple.security.application-groups"],
            "privacy": privacy,
        },
    })
    release = {
        "version": version,
        "buildVersion": build,
        "marketingVersion": f"Mellowsgram v{version}",
        "date": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "localizedDescription": f"Mellowsgram v{version} release from commit {commit[:12]} (Actions run {run_id}).",
        "downloadURL": f"{BASE_URL}/ipa/{filename}",
        "size": staged_ipa.stat().st_size,
        "minOSVersion": str(info["MinimumOSVersion"]),
    }
    previous = app.get("versions", [])
    versions = [release] + [value for value in previous if value.get("version") != version]
    versions.sort(key=version_key, reverse=True)
    app["versions"] = versions[:MAX_VERSIONS]

    if destination.exists():
        staged_ipa.unlink()
    else:
        os.replace(staged_ipa, destination)
    destination.chmod(0o644)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=ROOT, prefix=".source-", delete=False) as output:
        json.dump(source, output, ensure_ascii=False, indent=2)
        output.write("\n")
        temporary_path = Path(output.name)
    temporary_path.chmod(0o644)
    os.replace(temporary_path, source_path)
    retained_urls = {value["downloadURL"] for value in app["versions"]}
    for old_release in previous:
        url = old_release.get("downloadURL", "")
        prefix = f"{BASE_URL}/ipa/"
        if url not in retained_urls and url.startswith(prefix):
            old_filename = url[len(prefix):]
            if re.fullmatch(r"Mellowsgram-[0-9]+\.[0-9]+\.[0-9]+-[0-9]+\.ipa", old_filename):
                (ROOT / "ipa" / old_filename).unlink(missing_ok=True)
    return destination


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ipa", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--commit", required=True)
    args = parser.parse_args()
    destination = publish(args.ipa, args.tag, args.run_id, args.commit)
    print(f"Published {destination.name} ({destination.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
