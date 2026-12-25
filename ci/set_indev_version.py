#!/usr/bin/env python3
"""Set the marketing version for an InDev build on the CI runner."""

import argparse
import json
from pathlib import Path


def indev_version(run_number: int, attempt: int) -> str:
    # Reserve two decimal digits per attempt so reruns also get a new version.
    if run_number < 1 or not 1 <= attempt <= 99:
        raise ValueError("Invalid Actions run number or attempt")
    return f"1.0.{run_number * 100 + attempt}"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run-number", type=int, required=True)
    parser.add_argument("--attempt", type=int, required=True)
    parser.add_argument("--versions", type=Path, default=Path("versions.json"))
    args = parser.parse_args()
    version = indev_version(args.run_number, args.attempt)
    versions = json.loads(args.versions.read_text(encoding="utf-8"))
    versions["app"] = version
    args.versions.write_text(json.dumps(versions, indent=4) + "\n", encoding="utf-8")
    print(f"InDev marketing version: {version}")


if __name__ == "__main__":
    main()
