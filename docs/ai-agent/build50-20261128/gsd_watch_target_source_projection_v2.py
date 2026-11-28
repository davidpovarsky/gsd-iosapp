#!/usr/bin/env python3
"""Read-only, exact-source applicability for the three reviewed GSD Watch views."""
import hashlib
import json
import subprocess
from pathlib import PurePosixPath

BASE = "a6d4d78899b990216468cb9d3cec2c11c74a552e"
CANDIDATE = "2e758a1d33473fb3f5fbc4ed8b4325533f395114"
SDK = "018981a3af55f4e524c3c3886003991eb243e7c3"
PROJECT_YAML = "38b04ec8f59fc933e53fd224e62744bb71723478"
GENERATED_PROJECT = "6742f819049d79ac6a2920f8550ec3eff9efd15c"
CHANGED = frozenset(("Watch/CaptureView.swift", "Watch/DoFirstView.swift", "Watch/TodayView.swift"))

def need(value, message):
    if not value:
        raise ValueError(message)

def git(repo, *args):
    return subprocess.run(
        ["git", "-C", str(repo), *args], check=True, capture_output=True
    ).stdout

def tree(repo, revision):
    rows = {}
    for entry in git(repo, "ls-tree", "-r", "-z", "--full-tree", revision).split(b"\0"):
        if not entry:
            continue
        fields, raw_path = entry.split(b"\t", 1)
        mode, kind, oid = fields.decode("ascii").split()
        path = raw_path.decode("utf-8")
        need(path not in rows and not PurePosixPath(path).is_absolute()
             and ".." not in PurePosixPath(path).parts, "Ambiguous Git path")
        rows[path] = {"mode": mode, "kind": kind, "oid": oid}
    return rows

def validate_trees(before, after):
    need(set(before) == set(after), "Tracked membership changed")
    changed = {path for path in before if before[path] != after[path]}
    need(changed == CHANGED, "Changes are not exactly the three reviewed Watch views")
    for path in CHANGED:
        need(before[path]["kind"] == after[path]["kind"] == "blob"
             and before[path]["mode"] == after[path]["mode"] == "100644",
             "Watch source type or executable mode changed")
    unchanged = {path: before[path] for path in sorted(before) if path not in CHANGED}
    return hashlib.sha256(json.dumps(unchanged, sort_keys=True, separators=(",", ":")).encode()).hexdigest()

def validate(repo):
    need(git(repo, "rev-parse", "HEAD").decode().strip() == CANDIDATE,
         "Candidate checkout is not the reviewed source")
    need(not git(repo, "status", "--porcelain"), "Candidate checkout is dirty")
    git(repo, "merge-base", "--is-ancestor", BASE, CANDIDATE)
    before, after = tree(repo, BASE), tree(repo, CANDIDATE)
    projection = validate_trees(before, after)
    need(after["project.yml"]["oid"] == PROJECT_YAML
         and after["GSD.xcodeproj/project.pbxproj"]["oid"] == GENERATED_PROJECT,
         "Reviewed target graph changed")
    lock = json.loads(git(repo, "show", CANDIDATE + ":HanlinSDK.lock.json"))
    need(lock["revision"] == SDK, "SDK source pin changed")
    changes = {}
    for path in sorted(CHANGED):
        changes[path] = {}
        for name, revision, entries in (("before", BASE, before), ("after", CANDIDATE, after)):
            blob = git(repo, "show", revision + ":" + path)
            changes[path][name] = {**entries[path], "bytes": len(blob),
                "sha256": hashlib.sha256(blob).hexdigest()}
    return {
        "schemaVersion": 1,
        "kind": "GSDWatchTargetSourceProjection",
        "baseSourceSHA": BASE,
        "candidateSourceSHA": CANDIDATE,
        "baseTree": git(repo, "rev-parse", BASE + "^{tree}").decode().strip(),
        "candidateTree": git(repo, "rev-parse", CANDIDATE + "^{tree}").decode().strip(),
        "trackedFiles": len(before),
        "unchangedFiles": len(before) - len(CHANGED),
        "unchangedProjectionSHA256": projection,
        "changedFiles": changes,
        "projectYAMLBlob": after["project.yml"]["oid"],
        "generatedProjectBlob": after["GSD.xcodeproj/project.pbxproj"]["oid"],
        "targetMembership": {path: ["GSDWatch"] for path in sorted(CHANGED)},
        "targetGraphBinding": "Exact independently reviewed project.yml and generated project blobs",
        "phoneEmbedsWatch": True,
        "sdkRevision": SDK,
        "watchSharedUnchanged": all(before[p] == after[p] for p in before if p.startswith("WatchShared/")),
        "scope": "Exact source applicability only; original native receipts retain their actual source identities",
        "nativeExecutions": 0,
        "nativeEvidenceRelabeled": False,
        "oldPhoneBundleQualifiesIntegratedWatchEmbedding": False,
        "newIntegratedArchiveRequired": True,
        "physicalWatchAcceptance": False,
        "reverseTransportAcceptance": False,
        "releaseReady": False
    }
