#!/usr/bin/env python3
"""Helpers for .github/workflows/firmware-release.yml.

  firmware_release.py bump 1.3.0
      Write the version into prj.conf. It must be higher than the current one.

  firmware_release.py manifest zephyr.signed.bin URL
      Describe the built image in firmware-manifest.json, which the app reads
      to find updates.
"""

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

DEVICE_DIR = Path(__file__).resolve().parent.parent
PRJ_CONF = DEVICE_DIR / "prj.conf"
MANIFEST = DEVICE_DIR / "firmware-manifest.json"

VERSION = re.compile(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")
# The version the device reports over BLE (Device Information Service).
SETTING = re.compile(rb'^CONFIG_BT_DIS_SW_REV_STR="([^"]*)"', re.MULTILINE)
MCUBOOT_MAGIC = bytes.fromhex("3db8f396")


def parse(version: str) -> tuple[int, ...]:
    match = VERSION.fullmatch(version)
    if not match:
        sys.exit(f"'{version}' is not a version like 1.3.0")
    return tuple(map(int, match.groups()))


def read_config() -> tuple[bytes, str]:
    # Bytes, so that the line endings of the file stay as they are.
    config = PRJ_CONF.read_bytes()
    found = SETTING.findall(config)
    if len(found) != 1:
        sys.exit(f"Expected CONFIG_BT_DIS_SW_REV_STR once in {PRJ_CONF}, "
                 f"found it {len(found)} times")
    return config, found[0].decode()


def bump(new: str) -> None:
    config, current = read_config()
    if parse(new) <= parse(current):
        sys.exit(f"{new} is not higher than the current version {current}")
    setting = f'CONFIG_BT_DIS_SW_REV_STR="{new}"'.encode()
    PRJ_CONF.write_bytes(SETTING.sub(setting, config))
    print(f"{current} -> {new}")


def write_manifest(image: Path, url: str) -> None:
    _, version = read_config()
    data = image.read_bytes()
    if not data.startswith(MCUBOOT_MAGIC):
        sys.exit(f"{image} is not an MCUboot image")
    # Otherwise the app would offer the same update again after installing it.
    if version.encode() + b"\0" not in data:
        sys.exit(f"{image} does not contain version {version}")
    manifest = {
        "version": version,
        "url": url,
        "size": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
    }
    MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", newline="\n")
    print(MANIFEST.read_text())


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    bump_parser = commands.add_parser("bump")
    bump_parser.add_argument("version")
    manifest_parser = commands.add_parser("manifest")
    manifest_parser.add_argument("image", type=Path)
    manifest_parser.add_argument("url")
    args = parser.parse_args()

    if args.command == "bump":
        bump(args.version)
    else:
        write_manifest(args.image, args.url)


if __name__ == "__main__":
    main()
