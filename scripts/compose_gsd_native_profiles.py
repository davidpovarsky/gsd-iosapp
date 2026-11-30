#!/usr/bin/env python3
"""Compose four bounded original profiles; partial or unreviewed evidence never passes fully."""
from __future__ import annotations
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path

BASE = ["test01LocalizedNavigationEditorChartsAndRTL", "test03LocalizedWidgetView",
        "test04LocalizedHanlinProvidersAndChatGPTAccount"]
CLOUD = "test02CloudChangesArriveAfterClosedAppAndLocalChangesUpload"
EXPECTED = {(family, language) for family in ["iPhone", "iPad"] for language in ["en", "he"]}


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def compose(binding, receipts, visual=None):
    profiles, devices, evidence, runs = set(), set(), [], []
    visual_rows = visual.get("reviews", []) if visual else []
    if visual and ({(v["family"], v["language"]) for v in visual_rows} != EXPECTED or len(visual_rows) != 4):
        raise ValueError("Visual review must cover exactly all four profiles")
    reviewed = {(v["family"], v["language"]): v for v in visual_rows}
    tests = 0
    for path in receipts:
        receipt = json.loads(path.read_text())
        profile = receipt["family"], receipt["language"]
        if profile not in EXPECTED or profile in profiles:
            raise ValueError("Missing, duplicate, or unknown original profile")
        profiles.add(profile)
        if receipt.get("mode") != "original-native-release-partial" or receipt.get("passed") is not True or receipt.get("fullNativeAcceptance") is not False:
            raise ValueError("A partial profile did not pass its original gates")
        if receipt["sourceSHA"] != binding["sourceSHA"] or receipt["sdkRevision"] != binding["sdkRevision"]:
            raise ValueError("Profile source or SDK differs from the admitted binding")
        expected = BASE + ([CLOUD] if profile == ("iPad", "he") else [])
        expected_ids = {"GSDCloudReleaseUITests/" + name + "()" for name in expected}
        actual = receipt["actualCases"]
        if set(actual) != expected_ids or any(v != "Passed" for v in actual.values()):
            raise ValueError("The exact original method set did not pass")
        if receipt["verifiedTestExecutions"] != len(expected) or receipt["selectedTests"] != expected:
            raise ValueError("Original selected-case count differs")
        if receipt.get("temporaryDeviceDeleted") is not True or receipt["actualDeviceId"] in devices:
            raise ValueError("Each original profile must use and retire its own fresh device")
        devices.add(receipt["actualDeviceId"])
        original_path = Path(receipt["originalReceipt"])
        if sha(original_path) != receipt["originalReceiptSHA256"]:
            raise ValueError("Original helper receipt changed")
        original = json.loads(original_path.read_text())
        if original.get("profile") != "native-release-partial" or original.get("passed") is not False or len(original["runs"]) != 1:
            raise ValueError("Original partial receipt claims incorrect scope")
        run = original["runs"][0]
        if (run["family"], run["language"]) != profile or run.get("passed") is not True or run.get("cleanupErrors"):
            raise ValueError("Original run or cleanup did not pass")
        if run.get("cloudRoundTrip") != (profile == ("iPad", "he")) or run.get("commandTimeoutSeconds") != (1800 if profile == ("iPad", "he") else 1200):
            raise ValueError("Original cloud routing or time allowance changed")
        folder = original_path.parent / (profile[0].lower() + "-" + profile[1])
        summary_path, cases_path = folder / "test-summary.json", folder / "test-cases.json"
        if sha(summary_path) != receipt["summarySHA256"] or sha(cases_path) != receipt["casesSHA256"]:
            raise ValueError("Actual XCTest evidence changed")
        summary = json.loads(summary_path.read_text())
        observed = {d["device"]["deviceId"].upper() for d in summary.get("devicesAndConfigurations", [])}
        if observed != {receipt["actualDeviceId"].upper()} or summary.get("skippedTests") != 0 or summary.get("failedTests") != 0 or summary.get("passedTests") != len(expected) or summary.get("totalTestCount") != len(expected):
            raise ValueError("Actual device, zero-skip policy, or counts differ")
        images = {str(p): sha(p) for p in sorted((folder / "screenshots").rglob("*.png"))}
        if not images:
            raise ValueError("Original profile screenshots are missing")
        visual_passed = False
        if visual:
            review = reviewed[profile]
            visual_passed = review.get("passed") is True and review.get("images") == images and bool(review.get("notes"))
            if not visual_passed:
                raise ValueError("Visual review must explicitly cover every retained original PNG")
        evidence.append({"family": profile[0], "language": profile[1], "controllerReceipt": str(path),
                         "controllerReceiptSHA256": sha(path), "actualDeviceId": receipt["actualDeviceId"],
                         "caseCount": len(expected), "screenshots": images, "visualReviewPassed": visual_passed})
        runs.append({**run, "source_sha": binding["sourceSHA"],
                     "controller_receipt_sha256": sha(path)})
        tests += len(expected)
    if profiles != EXPECTED or tests != 13:
        raise ValueError("Full original acceptance requires all four profiles and exactly thirteen cases")
    return {"sourceSHA": binding["sourceSHA"], "sdkRevision": binding["sdkRevision"],
            "profile": "native-release", "nativeTestsPassed": True,
            "composition": "four-bounded-original-native-profiles", "runs": runs,
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "verifiedTestExecutions": tests, "skippedTests": 0, "profiles": evidence,
            "originalTimeAllowancesAndAssertionsUnchanged": True,
            "visualReviewPassed": bool(visual), "passed": bool(visual)}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--binding", required=True, type=Path)
    p.add_argument("--receipts", required=True, nargs=4, type=Path)
    p.add_argument("--visual-review", type=Path)
    p.add_argument("--output", required=True, type=Path)
    a = p.parse_args()
    if a.output.exists():
        raise RuntimeError("Never replace a prior acceptance receipt")
    value = compose(json.loads(a.binding.read_text()), a.receipts,
                    json.loads(a.visual_review.read_text()) if a.visual_review else None)
    value["bindingSHA256"] = sha(a.binding)
    if a.visual_review:
        value["visualReviewReceiptSHA256"] = sha(a.visual_review)
    a.output.write_text(json.dumps(value, indent=2) + "\n")
    print(json.dumps({"receipt": str(a.output), "nativeTestsPassed": value["nativeTestsPassed"],
                      "visualReviewPassed": value["visualReviewPassed"], "passed": value["passed"]}))


if __name__ == "__main__":
    main()
