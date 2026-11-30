import hashlib
import json
from pathlib import Path
import tempfile
import unittest

import compose_gsd_native_profiles as compositor


class CompositionPolicyTests(unittest.TestCase):
    """Synthetic file fixtures test acceptance policy, never native behavior or visual quality."""
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="gsd-composition-policy-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.binding = {"sourceSHA": "fixture-source", "sdkRevision": "fixture-sdk"}
        self.receipts = []
        self.reviews = []
        for i, (family, language) in enumerate([(f, l) for f in ("iPhone", "iPad") for l in ("en", "he")]):
            folder = self.root / f"profile-{i}"
            profile = folder / "baseline" / (family.lower() + "-" + language)
            (profile / "screenshots").mkdir(parents=True)
            image = profile / "screenshots/fixture.png"
            image.write_bytes(b"policy fixture only, not a native screenshot")
            cases = compositor.BASE + ([compositor.CLOUD] if (family, language) == ("iPad", "he") else [])
            device = f"00000000-0000-0000-0000-{i + 1:012d}"
            cloud = (family, language) == ("iPad", "he")
            original = {"profile": "native-release-partial", "passed": False, "runs": [{
                "family": family, "language": language, "passed": True, "simulatorId": device,
                "cloudRoundTrip": cloud, "commandTimeoutSeconds": 1800 if cloud else 1200,
                "selectedTests": cases, "verifiedPassedTests": cases}]}
            original_path = folder / "baseline/native-ui-receipt.json"
            self.write(original_path, original)
            summary = {"devicesAndConfigurations": [{"device": {"deviceId": device}}],
                       "passedTests": len(cases), "totalTestCount": len(cases), "failedTests": 0, "skippedTests": 0}
            self.write(profile / "test-summary.json", summary)
            actual = {"GSDCloudReleaseUITests/" + case + "()": "Passed" for case in cases}
            self.write(profile / "test-cases.json", actual)
            receipt = {"mode": "original-native-release-partial", "passed": True,
                       "fullNativeAcceptance": False, **self.binding,
                       "family": family, "language": language, "actualCases": actual,
                       "selectedTests": cases, "verifiedTestExecutions": len(cases),
                       "temporaryDeviceDeleted": True, "actualDeviceId": device,
                       "originalReceipt": str(original_path), "originalReceiptSHA256": compositor.sha(original_path),
                       "summarySHA256": compositor.sha(profile / "test-summary.json"),
                       "casesSHA256": compositor.sha(profile / "test-cases.json")}
            path = folder / "controller-receipt.json"
            self.write(path, receipt)
            self.receipts.append(path)
            self.reviews.append({"family": family, "language": language, "passed": True,
                                 "notes": "Synthetic acceptance-policy fixture, not an actual visual review",
                                 "images": {str(image): compositor.sha(image)}})

    def write(self, path, value):
        path.write_text(json.dumps(value))

    def test_full_evidence_projects_into_the_unchanged_release_schema(self):
        ui = compositor.compose(self.binding, self.receipts, {"reviews": self.reviews})
        # These are the existing release workflow's UI shape and scope checks.
        self.assertTrue(ui["passed"])
        self.assertEqual(ui["profile"], "native-release")
        self.assertEqual(len(ui["runs"]), 4)
        self.assertEqual({(r["family"], r["language"]) for r in ui["runs"]}, compositor.EXPECTED)
        self.assertTrue(all(r["passed"] is True for r in ui["runs"]))
        cloud = [r for r in ui["runs"] if r["cloudRoundTrip"]]
        self.assertEqual([(r["family"], r["language"]) for r in cloud], [("iPad", "he")])
        self.assertIn(compositor.CLOUD, cloud[0]["verifiedPassedTests"])
        self.assertEqual(ui["verifiedTestExecutions"], 13)

    def test_missing_visual_review_cannot_claim_full_acceptance(self):
        result = compositor.compose(self.binding, self.receipts)
        self.assertTrue(result["nativeTestsPassed"])
        self.assertFalse(result["passed"])
        self.assertFalse(result["visualReviewPassed"])

    def test_missing_or_duplicate_profile_is_rejected(self):
        for paths in [self.receipts[:3], [*self.receipts[:3], self.receipts[0]]]:
            with self.subTest(paths=paths), self.assertRaises(ValueError):
                compositor.compose(self.binding, paths)

    def test_actual_skipped_case_is_rejected_even_with_updated_hash(self):
        path = self.receipts[0]
        receipt = json.loads(path.read_text())
        summary = Path(receipt["originalReceipt"]).parent / "iphone-en/test-summary.json"
        value = json.loads(summary.read_text())
        value["skippedTests"] = 1
        self.write(summary, value)
        receipt["summarySHA256"] = compositor.sha(summary)
        self.write(path, receipt)
        with self.assertRaises(ValueError):
            compositor.compose(self.binding, self.receipts)

    def test_visual_review_must_bind_all_original_images(self):
        self.reviews[0]["images"] = {}
        with self.assertRaises(ValueError):
            compositor.compose(self.binding, self.receipts, {"reviews": self.reviews})


if __name__ == "__main__":
    unittest.main()
