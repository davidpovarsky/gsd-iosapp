"""Diagnostic bindings: original full Calendar case/store with explicit fresh-simulator trace only."""
from __future__ import annotations
import hashlib,json,os,pathlib,plistlib,subprocess,sys
sys.dont_write_bytecode=True
ROOT=pathlib.Path("/Users/m1/builds/gsd-workspace-routing-naama-v5-c82b4f9b")
SOURCE=ROOT/"source"
SHA=APP_SHA="8edfce7db09d80a73ea3abb6b04d2ba71b3eae2c"
BUILD="."
SOURCE_MANIFEST_SHA256="0a741f0979b8e6552279e95a766bd59bec6629043e32ec9b35b78e51af89ead5"
PRODUCTS_MANIFEST_SHA256="db73f6ebefb18f24a78a82cdb6e0249d843c3fac4700ac8903f44828aec3748e"
SDK_SHA="53492f1a3bdc837e8d507968326e5e803566cf4b"
SDK_INSTALLER_SHA256="a3d48015fe40ac67c3e375fbfdf0404cd77c83ae17fdb6e01f975d5c868b4463"
sys.path[:0]=[str(ROOT/"controller"),str(SOURCE/"scripts")]
import calendar_native_driver_v1 as full
import gsd_local_supplemental_validation as native
ENV=native.safe_environment(pathlib.Path("/Applications/Xcode.app/Contents/Developer"))
ENV["PYTHONDONTWRITEBYTECODE"]="1"
def dump(path,value):full.append_json(path,value)
def command(argv,timeout=60):
 result=subprocess.run(list(map(str,argv)),env=ENV,text=True,capture_output=True,timeout=timeout)
 assert result.returncode==0,{"command":list(map(str,argv)),"exit":result.returncode,"output":result.stdout[-3000:]+result.stderr[-3000:]}
 return result.stdout
def current_manifest():
 manifest=json.loads((ROOT/"source-manifest-identity.json").read_text())
 digest=hashlib.sha256(json.dumps(manifest,sort_keys=True,separators=(",",":")).encode()).hexdigest()
 assert digest==SOURCE_MANIFEST_SHA256
 assert manifest["commit"]==SHA and manifest["tree"]=="d337094ce68da8a57056a7dd9573c90a1a78a280"
 assert len(manifest["files"])==1837
 return manifest
def actual_source():
 result=full.source_guard(SOURCE,current_manifest())
 assert result["testSHA256"]=="19769cc7f487f994832749d8d6e58b7fa2f479f0192fb34b7091689971e32c2f"
 result["diagnosticOnly"]=True
 return result
def products():
 prepared=json.loads((ROOT/"identity-preparation-result.json").read_text())
 assert prepared["passed"] is True and prepared["sourceSHA"]==SHA
 built=json.loads((ROOT/"bft-identity-result.json").read_text())
 assert built["exit"]==0 and built["source_sha"]==SHA
 binding=json.loads((ROOT/"calendar-identity-binary-binding.json").read_text())
 assert binding["passed"] is True and binding["sourceSHA"]==SHA
 assert binding["buildReceiptSHA256"]==full.sha(ROOT/"bft-identity-result.json")
 manifest_path=ROOT/"products-manifest-identity.json"
 assert full.sha(manifest_path)==PRODUCTS_MANIFEST_SHA256
 path=ROOT/"Products-identity"
 assert full.tree_manifest(path)==json.loads(manifest_path.read_text())
 for app in ["GSD.app","GSDScreenshotTests-Runner.app"]:
  command(["codesign","--verify","--deep","--strict",path/"Debug-iphonesimulator"/app])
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
    target.setdefault("UITargetAppEnvironmentVariables", {}).update({
        "GSD_WORKSPACE_EDITOR_DIAGNOSTIC": "1",
        "GSD_SYSTEM_SURFACE_FRESH_SIMULATOR": variables["GSD_SYSTEM_SURFACE_FRESH_SIMULATOR"],
        "GSD_SYSTEM_SURFACE_SIMULATOR_UDID": device})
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

def collect_trace(device,evidence):
 # Ownership/freshness comes from the original OwnedDevices creation receipt.
 # These reads occur before the existing shutdown of that owned simulator.
 container=pathlib.Path(command(["xcrun","simctl","get_app_container",device,"com.itorah.gsd","data"]).strip()).resolve(strict=True)
 assert device in container.parts and "Containers" in container.parts
 directory=container/"tmp/gsd-editor-routing-diagnostic-v1"
 assert directory.is_dir() and not directory.is_symlink()
 files=sorted(directory.glob("trace-*.jsonl"));assert 1<=len(files)<=8
 target=evidence/"routing-trace";target.mkdir(mode=0o700)
 allowed={"schema","event","sequence","pid","unixTime","uptime","sceneID","routeID","editorID","state","pendingCount","allowed","hasTitle"}
 result=[]
 for path in files:
  assert path.is_file() and not path.is_symlink() and 0<path.stat().st_size<=192*1024
  data=path.read_bytes();rows=[json.loads(line) for line in data.splitlines() if line.strip()]
  assert 1<=len(rows)<=96
  assert all(set(row)<=allowed and row["schema"]=="gsd-editor-routing-diagnostic-v1" for row in rows)
  assert all(row["pid"]==rows[0]["pid"] and path.name=="trace-"+str(row["pid"])+".jsonl" for row in rows)
  assert [row["sequence"] for row in rows]==list(range(1,len(rows)+1))
  dest=target/path.name;dest.write_bytes(data);dest.chmod(0o600)
  result.append({"path":str(dest),"sha256":hashlib.sha256(data).hexdigest(),"bytes":len(data),"events":len(rows),"pid":rows[0]["pid"]})
 return {"diagnosticOnly":True,"simulator":device,"files":result,"events":sum(x["events"] for x in result),"applicationArgumentsUnchanged":True}
