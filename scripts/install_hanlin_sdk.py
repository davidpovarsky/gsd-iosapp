#!/usr/bin/env python3
"""Install GSD's locked, original Hanlin SDK using its canonical installer."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.request import Request, urlopen

HOST = Path(__file__).resolve().parents[1]
SDK_PATH = Path("Scripts/SDK")
BOOTSTRAP_LIMIT = 2_000_000
BOOTSTRAP_PINS = {
    "install.py": "installerSHA256",
    "native_artifacts.py": "nativeArtifactsSHA256",
}


def run_installer(installer: Path) -> int:
    result = subprocess.call([sys.executable, str(installer), "--host-root", str(HOST), *sys.argv[1:]])
    if result or any(flag in sys.argv[1:] for flag in ("-h", "--help")):
        return result
    # Both native rendering and portable cloud authoring consume the same original
    # SDK pin. The helper copies immutable original Git objects without a fork.
    portable = [sys.executable, str(HOST / "cloud/sync-hanlin-sdk.py"),
                "--sdk-checkout", str(HOST / "Vendor/HanlinSDK")]
    if "--check" in sys.argv[1:]:
        portable.append("--check")
    return subprocess.call(portable)


def matches_installed_file(path: Path, expected: str) -> bool:
    if not path.is_file():
        return False
    with path.open("rb") as source:
        content = source.read(BOOTSTRAP_LIMIT + 1)
    return (len(content) <= BOOTSTRAP_LIMIT
            and hashlib.sha256(content.replace(b"\r\n", b"\n")).hexdigest() == expected)


def main() -> int:
    lock = json.loads((HOST / "HanlinSDK.lock.json").read_text(encoding="utf-8"))
    revision = lock.get("revision")
    if not isinstance(revision, str) or not re.fullmatch(r"[a-f0-9]{40}", revision):
        raise ValueError("Hanlin SDK requires a complete immutable revision")
    pins = {}
    for filename, key in BOOTSTRAP_PINS.items():
        digest = lock.get(key)
        if not isinstance(digest, str) or not re.fullmatch(r"[a-f0-9]{64}", digest):
            raise ValueError(f"Hanlin SDK requires its canonical {key} digest")
        pins[filename] = digest

    installed = HOST / "Vendor/HanlinSDK" / SDK_PATH
    if all(matches_installed_file(installed / filename, digest) for filename, digest in pins.items()):
        return run_installer(installed / "install.py")
    if "--check" in sys.argv[1:]:
        raise RuntimeError("Run scripts/install_hanlin_sdk.py before checking the installation")

    # The original installer loads its native-artifact helper from the same directory.
    with tempfile.TemporaryDirectory(prefix="gsd-hanlin-sdk-") as directory:
        staging = Path(directory)
        for filename, digest in pins.items():
            url = f"https://raw.githubusercontent.com/davidpovarsky/hanlin-ai/{revision}/{SDK_PATH.as_posix()}/{filename}"
            request = Request(url, headers={"User-Agent": "GSD-HanlinSDK-bootstrap"})
            with urlopen(request, timeout=60) as response:
                source = response.read(BOOTSTRAP_LIMIT + 1)
            if len(source) > BOOTSTRAP_LIMIT:
                raise RuntimeError(f"Unexpected Hanlin SDK bootstrap file size: {filename}")
            if hashlib.sha256(source).hexdigest() != digest:
                raise RuntimeError(f"Canonical bootstrap digest mismatch: {filename}")
            (staging / filename).write_bytes(source)
        return run_installer(staging / "install.py")


if __name__ == "__main__":
    raise SystemExit(main())
