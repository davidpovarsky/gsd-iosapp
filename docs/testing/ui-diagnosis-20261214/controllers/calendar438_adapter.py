"""Current-source bindings for the recovered original full Calendar acceptance."""
from __future__ import annotations
import hashlib, json, os, pathlib, plistlib, subprocess, sys
sys.dont_write_bytecode = True
ROOT = pathlib.Path("/Users/m1/builds/gsd-calendar-naama-v5-c82b4f9b")
SOURCE = ROOT / "source"
SHA = APP_SHA = "438231b278a950e167aa026f7a5577fe8cf98993"
BUILD = "."
SOURCE_MANIFEST_SHA256 = "f02637c0b35cf66a028d2a8d7c7c68f5174e467f1823a0f3e4882f9b08c67f04"
PRODUCTS_MANIFEST_SHA256 = "342418c393de2b2a2182865fa0a712e82c2af0a4d7e2790ee83c674cbad3b9f0"
SDK_SHA = "53492f1a3bdc837e8d507968326e5e803566cf4b"
SDK_INSTALLER_SHA256 = "a3d48015fe40ac67c3e375fbfdf0404cd77c83ae17fdb6e01f975d5c868b4463"
sys.path[:0] = [str(ROOT / "controller"), str(SOURCE / "scripts")]
import calendar_native_driver_v1 as full
import gsd_local_supplemental_validation as native
ENV = native.safe_environment(pathlib.Path("/Applications/Xcode.app/Contents/Developer"))
ENV["PYTHONDONTWRITEBYTECODE"] = "1"
def dump(path, value):
    full.append_json(path, value)
def command(argv, timeout=60):
    result = subprocess.run(list(map(str, argv)), env=ENV, text=True, capture_output=True, timeout=timeout)
    assert result.returncode == 0, {"command": argv, "exit": result.returncode, "output": result.stdout[-3000:] + result.stderr[-3000:]}
    return result.stdout
def current_manifest():
    manifest = json.loads((ROOT / "source-manifest.json").read_text())
    digest = hashlib.sha256(json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    assert digest == SOURCE_MANIFEST_SHA256
    assert manifest["commit"] == SHA and manifest["tree"] == "d75d5aea89c3744632166a7875bf270fd6ea2209"
    assert len(manifest["files"]) == 1834
    return manifest
def actual_source():
    manifest = current_manifest()
    result = full.source_guard(SOURCE, manifest)
    assert result["testSHA256"] == "19769cc7f487f994832749d8d6e58b7fa2f479f0192fb34b7091689971e32c2f"
    scope = json.loads((ROOT / "source-count-scope-receipt.json").read_text())
    assert scope["verified_original_git_blobs"] == 1820 and scope["original_symlinks"] == 3
    assert scope["original_to_clone_byte_differences"] == []
    assert {p["path"] for p in scope["added_only"]} <= {name for name in manifest["files"] if name.startswith("docs/")}
    result["originalNativeInputCount"] = 1820
    result["additionalTrackedDocumentationCount"] = 14
    return result
def products():
    receipt = json.loads((ROOT / "preparation-result.json").read_text())
    assert receipt["passed"] is True and receipt["source_sha"] == SHA
    manifest_path = ROOT / "products-manifest.json"
    assert full.sha(manifest_path) == PRODUCTS_MANIFEST_SHA256
    path = ROOT / "DD/Build/Products"
    assert full.tree_manifest(path) == json.loads(manifest_path.read_text())
    assert receipt["products"]["clone_matches_original"] is True
    assert receipt["products"]["original_manifest_sha256"] == "c088189b8a473beffe69a295e1e3e61680cc2037a40e92c21eaed6e958840def"
    for app in ["GSD.app", "GSDScreenshotTests-Runner.app"]:
        command(["codesign", "--verify", "--deep", "--strict", path / "Debug-iphonesimulator" / app])
    return path
def sdk_state():
    sdk = SOURCE / "Vendor/HanlinSDK"
    head = command(["git", "-C", sdk, "rev-parse", "HEAD"]).strip()
    assert head == SDK_SHA
    installer = pathlib.Path("/Users/m1/builds/gsd-root-editor-naama-v5-c82b4f9b/sdk-bootstrap/Scripts/SDK/install.py")
    assert full.sha(installer) == SDK_INSTALLER_SHA256
    command(["/opt/homebrew/bin/python3.12", installer, "--host-root", SOURCE,
             "--cache", "/Users/m1/builds/gsd-root-editor-naama-v5-c82b4f9b/sdk-cache",
             "--source-cache", "/Users/m1/builds/lorvex-kit-yuval-v5-c82b4f9b/hanlin-sdk534-source.git",
             "--check"], timeout=180)
    changed = command(["git", "-C", sdk, "diff", "--name-only"]).splitlines()
    return {"head": head, "originalInstallerSHA256": SDK_INSTALLER_SHA256,
            "originalInstallerCheckExit": 0, "changedPaths": sorted(changed),
            "generatedFiles": {name: full.sha(sdk / name) for name in
                              ["Package.swift", "docs/agent-sdk/unified-package-manifest.json"]}}
def test_config(evidence, product, method, device, variables):
    original = list(product.glob("*.xctestrun"))
    assert len(original) == 1
    data = plistlib.loads(original[0].read_bytes())
    targets = [t for c in data.get("TestConfigurations", []) for t in c.get("TestTargets", [])
               if t.get("BlueprintName") == "GSDScreenshotTests"]
    if not targets:
        targets = [v for k, v in data.items() if isinstance(v, dict)
                   and (v.get("BlueprintName") == "GSDScreenshotTests" or k == "GSDScreenshotTests")]
    assert len(targets) == 1
    target = targets[0]
    target["OnlyTestIdentifiers"] = [method]
    target.setdefault("EnvironmentVariables", {}).update(variables)
    output = evidence / "focused.xctestrun"
    output.write_bytes(plistlib.dumps(full.replace_testroot(data, product)))
    language = variables["GSD_TEST_LANGUAGE"]
    assert language in {"en", "he"}
    return ["xcodebuild", "test-without-building", "-xctestrun", str(output),
            "-destination", "platform=iOS Simulator,id=" + device, "-destination-timeout", "90",
            "-parallel-testing-enabled", "NO", "-collect-test-diagnostics", "never",
            "-resultBundlePath", str(evidence / "Calendar.xcresult"), "-testLanguage", language,
            "-testRegion", "IL" if language == "he" else "US",
            "-only-testing:GSDScreenshotTests/" + method]
def shutdown(device):
    return full.short_command(["xcrun", "simctl", "shutdown", device], environment=ENV, timeout=90)
