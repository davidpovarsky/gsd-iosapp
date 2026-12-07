#!/usr/bin/env python3
"""Run the original nine notification scope cases with actual TaskStore and GRDB on macOS."""
import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

EXPECTED = [
    "cold_action_retains_original_scope_until_attach",
    "cross_account_action_cannot_mutate_same_id_task",
    "matching_scope_actions_reach_canonical_store",
    "legacy_invalid_and_paused_actions_complete_without_writes",
    "queued_action_cannot_cross_account_dataset_replacement",
    "missing_task_and_read_error_complete_once",
    "persisted_open_refuses_cross_account_and_legacy_payloads",
    "scoped_open_revalidates_after_suspended_fetch",
    "valid_open_reads_canonical_task_without_mutation",
]

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def prepare(source, output):
    package = output / "package"
    target = package / "Sources/NotificationScopeAcceptance"
    stub = package / "Sources/UIKit"
    target.mkdir(parents=True)
    stub.mkdir(parents=True)
    inputs = {}
    for path in sorted((source / "GSDKit/Sources").rglob("*")):
        if path.is_file():
            inputs[str(path.relative_to(source))] = digest(path)
    for relative in ("GSDKit/Package.swift", "GSDKit/Package.resolved",
                     "App/Notifications/ReminderActionInbox.swift", "App/Watch/WatchMutationGate.swift",
                     "Acceptance/NotificationScope/NotificationScopeAcceptance.swift"):
        inputs[relative] = digest(source / relative)
    fixture = source / "Acceptance/NotificationScope/NotificationScopeAcceptance.swift"
    shutil.copyfile(fixture, target / fixture.name)
    shutil.copyfile(fixture, stub / fixture.name)
    for relative in ("App/Notifications/ReminderActionInbox.swift", "App/Watch/WatchMutationGate.swift"):
        shutil.copyfile(source / relative, target / Path(relative).name)
    manifest = """// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "GSDNotificationScopeProbe",
    platforms: [.macOS(.v26)],
    dependencies: [.package(path: SOURCE_PATH)],
    targets: [
        .target(name: "UIKit", swiftSettings: [.define("GSD_NOTIFICATION_UIKIT_STUB")]),
        .executableTarget(name: "NotificationScopeAcceptance",
            dependencies: ["UIKit",
                           .product(name: "GSDModel", package: "GSDKit"),
                           .product(name: "GSDStore", package: "GSDKit"),
                           .product(name: "GSDSnapshot", package: "GSDKit")])
    ]
)
"""
    (package / "Package.swift").write_text(manifest.replace("SOURCE_PATH", json.dumps(str(source / "GSDKit"))))
    shutil.copyfile(source / "GSDKit/Package.resolved", package / "Package.resolved")
    pins = json.loads((source / "GSDKit/Package.resolved").read_text())["pins"]
    grdb = next(pin for pin in pins if pin["identity"] == "grdb.swift")
    receipt = {
        "sourceRoot": str(source), "files": inputs,
        "runnerSHA256": digest(Path(__file__)),
        "packageManifestSHA256": digest(package / "Package.swift"),
        "fixtureAndUIKitStubFullFileSHA256": digest(fixture),
        "platformDoubles": ["documented foreground-only UIApplication"],
        "realImplementations": ["ReminderActionInbox", "ReminderActionHandler", "WatchMutationGate",
                                "TaskStore", "GRDBTaskRepository", "GRDBSyncQueueRepository"],
        "database": "original in-memory AppDatabase; private defaults and gate identity per case",
        "expectedGRDBRevision": grdb["state"]["revision"],
        "physicalDeviceAcceptance": False, "systemNotificationDeliveryAcceptance": False,
        "personalAccounts": False, "externalNetworkInCases": False,
    }
    (output / "input-manifest.json").write_text(json.dumps(receipt, indent=2) + "\n")
    return package, receipt

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--scratch-path", type=Path)
    parser.add_argument("--prepare-only", action="store_true")
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    source, output = args.source_root.resolve(), args.output.resolve()
    if output.exists():
        raise ValueError("Output exists; preserve prior evidence")
    if not args.prepare_only and platform.system() != "Darwin":
        raise RuntimeError("Execute Swift only on the owned Apple runner")
    output.mkdir(parents=True)
    package, manifest = prepare(source, output)
    if args.prepare_only:
        print(json.dumps({"prepared": True, "executed": False, "package": str(package)}))
        return 0
    scratch = (args.scratch_path or output / "build").resolve()
    command = ["swift", "run", "--package-path", str(package), "--scratch-path", str(scratch),
               "-j", str(args.jobs), "NotificationScopeAcceptance"]
    env = dict(os.environ)
    env["GSD_NOTIFICATION_SCOPE_FIXTURE_ALLOWED"] = "1"
    env.pop("GSD_NOTIFICATION_SCOPE_FIXTURE_CASE", None)
    timed_out = False
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=600, env=env)
        out, err, code = result.stdout, result.stderr, result.returncode
    except subprocess.TimeoutExpired as failure:
        timed_out = True
        def decoded(value):
            return value.decode(errors="replace") if isinstance(value, bytes) else value or ""
        out, err, code = decoded(failure.stdout), decoded(failure.stderr), 124
    (output / "stdout.log").write_text(out)
    (output / "stderr.log").write_text(err)
    checks = [json.loads(line.removeprefix("NOTIFICATION_SCOPE_CHECK ")) for line in out.splitlines()
              if line.startswith("NOTIFICATION_SCOPE_CHECK ")]
    identities = [check["id"] for check in checks]
    grdb_path = scratch / "checkouts/GRDB.swift"
    rev = subprocess.run(["git", "-C", str(grdb_path), "rev-parse", "HEAD"], capture_output=True, text=True)
    dirty = subprocess.run(["git", "-C", str(grdb_path), "status", "--porcelain"], capture_output=True, text=True)
    dependency_exact = rev.returncode == 0 and rev.stdout.strip() == manifest["expectedGRDBRevision"] and dirty.returncode == 0 and not dirty.stdout
    changed = [relative for relative, sha in manifest["files"].items() if digest(source / relative) != sha]
    passed = code == 0 and identities == EXPECTED and all(c["passed"] for c in checks) and dependency_exact and not changed
    binary = scratch / "debug/NotificationScopeAcceptance"
    receipt = {
        "passed": passed, "returncode": code, "timedOut": timed_out,
        "command": command, "checks": checks, "expected": EXPECTED,
        "dependencyExactAndClean": dependency_exact, "actualGRDBRevision": rev.stdout.strip(),
        "changedInputs": changed, "inputManifestSHA256": digest(output / "input-manifest.json"),
        "stdoutSHA256": digest(output / "stdout.log"), "stderrSHA256": digest(output / "stderr.log"),
        "binarySHA256": digest(binary) if binary.is_file() else None,
        "physicalDeviceAcceptance": False, "systemNotificationDeliveryAcceptance": False,
    }
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps(receipt))
    return 0 if passed else 1

if __name__ == "__main__":
    sys.exit(main())
