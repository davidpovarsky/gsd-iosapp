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
INSTALLER_PATH = "Scripts/SDK/install.py"


def main() -> int:
    lock = json.loads((HOST / "HanlinSDK.lock.json").read_text(encoding="utf-8"))
    revision = lock.get("revision", "")
    if not re.fullmatch(r"[a-f0-9]{40}", revision):
        raise ValueError("Hanlin SDK requires a complete immutable revision")
    # The installer imports a sibling helper. Verify both before either runs.
    hashes = {"install.py": lock["installerSHA256"],
              "native_artifacts.py": lock["nativeArtifactsSHA256"]}
    if any(not re.fullmatch(r"[a-f0-9]{64}", value) for value in hashes.values()):
        raise ValueError("Hanlin SDK requires immutable bootstrap digests")
    installed = HOST / "Vendor/HanlinSDK" / INSTALLER_PATH
    cached = all(installed.with_name(name).is_file() and
                 hashlib.sha256(installed.with_name(name).read_bytes()).hexdigest() == expected
                 for name, expected in hashes.items())
    if not cached and "--check" in sys.argv[1:]:
        raise RuntimeError("Install the locked Hanlin SDK before checking it")
    with tempfile.TemporaryDirectory(prefix="gsd-hanlin-sdk-") as directory:
        installer = Path(directory) / "install.py"
        for name, expected in hashes.items():
            if cached:
                source = installed.with_name(name).read_bytes()
            else:
                url = f"https://raw.githubusercontent.com/davidpovarsky/hanlin-ai/{revision}/Scripts/SDK/{name}"
                request = Request(url, headers={"User-Agent": "GSD-HanlinSDK-bootstrap"})
                with urlopen(request, timeout=60) as response:
                    source = response.read()
            if hashlib.sha256(source).hexdigest() != expected:
                raise RuntimeError(f"Canonical {name} digest differs from the immutable lock")
            installer.with_name(name).write_bytes(source)
        return subprocess.call([sys.executable, str(installer), "--host-root", str(HOST), *sys.argv[1:]])


if __name__ == "__main__":
    raise SystemExit(main())
