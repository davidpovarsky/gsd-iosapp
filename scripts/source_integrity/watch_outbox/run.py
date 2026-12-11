#!/usr/bin/env python3
"""Run the real WatchOutbox and focused tests without unrelated package dependencies."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

parser = argparse.ArgumentParser()
parser.add_argument("--source", type=Path, required=True)
parser.add_argument("--build-cache", type=Path, required=True)
parser.add_argument("--evidence", type=Path, required=True)
parser.add_argument("--phase", choices=["baseline", "fixed"], required=True)
args = parser.parse_args()
source = args.source.resolve()
cache = args.build_cache.resolve()
evidence = args.evidence.resolve() / args.phase
if os.geteuid() == 0:
    raise SystemExit("Permission-failure regressions must run as a non-root user")
if source == cache or source in cache.parents or source == evidence or source in evidence.parents:
    raise SystemExit("Build and evidence paths must be outside the source checkout")
evidence.mkdir(parents=True, exist_ok=False)
package = cache / args.phase / "package"
package.mkdir(parents=True, exist_ok=False)
inputs = [
    ("GSDKit/Sources/GSDModel/Quadrant.swift", "Sources/GSDModel/Quadrant.swift"),
    ("GSDKit/Sources/GSDSnapshot/WatchAccountScope.swift", "Sources/GSDSnapshot/WatchAccountScope.swift"),
    ("GSDKit/Sources/GSDSnapshot/WatchCommand.swift", "Sources/GSDSnapshot/WatchCommand.swift"),
    ("GSDKit/Sources/GSDSnapshot/WatchOutbox.swift", "Sources/GSDSnapshot/WatchOutbox.swift"),
    ("GSDKit/Tests/GSDSnapshotTests/WatchOutboxFailureAtomicityTests.swift",
     "Tests/AtomicityTests/WatchOutboxFailureAtomicityTests.swift"),
]
manifest = []
for original, destination in inputs:
    raw = (source / original).read_bytes()
    target = package / destination
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(raw)
    assert target.read_bytes() == raw
    manifest.append({"path": original, "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest(),
                     "git_blob": hashlib.sha1(b"blob " + str(len(raw)).encode() + b"\0" + raw).hexdigest()})
package_manifest = '''// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "WatchOutboxIntegrityFixture",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "GSDModel"),
        .target(name: "GSDSnapshot", dependencies: ["GSDModel"]),
        .testTarget(name: "AtomicityTests", dependencies: ["GSDModel", "GSDSnapshot"])
    ]
)
'''
(package / "Package.swift").write_text(package_manifest)
command = ["xcrun", "swift", "test", "--package-path", str(package),
           "--scratch-path", str(cache / args.phase / "swiftpm"),
           "--cache-path", str(cache / "swiftpm-cache"),
           "--config-path", str(cache / "swiftpm-config"), "--jobs", "2",
           "--xunit-output", str(evidence / "tests.xml"),
           "--filter", "WatchOutboxFailureAtomicityTests"]
started = time.time()
run = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=240)
elapsed = time.time() - started
(evidence / "swift-test.log").write_text(run.stdout)
tests = []
xml_path = evidence / "tests.xml"
if not xml_path.exists() and (evidence / "tests-swift-testing.xml").exists():
    xml_path = evidence / "tests-swift-testing.xml"
evidence_format = "xunit"
if xml_path.exists():
    for case in ET.parse(xml_path).getroot().iter("testcase"):
        tests.append({"name": case.attrib.get("name"), "class": case.attrib.get("classname"),
                      "failed": case.find("failure") is not None or case.find("error") is not None,
                      "skipped": case.find("skipped") is not None})
else:
    # Require each exact terminal identity and total if neither XML output exists.
    evidence_format = "swift-testing-terminal-log"
    for name, status in re.findall(r"^[✔✘] Test (\w+)\(\) (passed|failed) after ", run.stdout, re.M):
        tests.append({"name": name, "class": "WatchOutboxFailureAtomicityTests",
                      "failed": status == "failed", "skipped": False})
expected_failures = {
    "missingContainerDoesNotEnqueue", "encodingFailureKeepsMemoryAndDisk",
    "failedAddKeepsMemoryAndDisk", "failedRemoveKeepsMemoryAndDisk",
    "failedAcknowledgementKeepsMemoryAndDisk", "retryAfterFailedAddDoesNotDuplicate",
}
expected_tests = expected_failures | {
    "noMatchingAcknowledgementDoesNotWrite", "missingRemovalStillReportsWriteFailure",
    "successfulMutationsPreserveOrderAndRoundTrip", "copyThenPublishConsumerGuardStillWorks",
    "legacyAndScopedCommandsKeepTheirIdentity",
}
def identity(case):
    return case["name"].split("(")[0].rsplit("/", 1)[-1]
failed = {identity(case) for case in tests if case["failed"]}
skipped = [case for case in tests if case["skipped"]]
verified = len(tests) == 11 and {identity(case) for case in tests} == expected_tests and not skipped
if evidence_format == "swift-testing-terminal-log":
    verified = verified and bool(re.search(r"^[✔✘] Test run with 11 tests in 1 suite (passed|failed) after ",
                                          run.stdout, re.M))
verified = verified and ((run.returncode != 0 and failed == expected_failures) if args.phase == "baseline"
                         else (run.returncode == 0 and not failed))
result = {
    "phase": args.phase, "verification": "PASS" if verified else "FAIL",
    "interpretation": ("Expected baseline defects reproduced" if args.phase == "baseline"
                       else "Fixed focused regression suite") if verified else "Receipt validation failed; inspect raw log",
    "test_returncode": run.returncode, "elapsed_seconds": elapsed, "command": command,
    "input_manifest": manifest, "source_adaptations": [], "tests": tests,
    "total": len(tests), "failed": len(failed), "passed": len(tests) - len(failed) - len(skipped),
    "skipped": len(skipped), "runner_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
    "test_evidence_format": evidence_format,
    "xml_path": str(xml_path) if xml_path.exists() else None,
    "fixture_manifest_sha256": hashlib.sha256(package_manifest.encode()).hexdigest(),
    "log_sha256": hashlib.sha256((evidence / "swift-test.log").read_bytes()).hexdigest(),
    "xml_sha256": hashlib.sha256(xml_path.read_bytes()).hexdigest() if xml_path.exists() else None,
    "limitations": "Focused native Foundation library tests; no app, Watch runtime, simulator, network or release acceptance",
}
(evidence / "result.json").write_text(json.dumps(result, indent=2) + "\n")
print(json.dumps(result))
raise SystemExit(0 if verified else 1)
