import os
import contextlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
sys.path.insert(0, str(Path(__file__).parent))
import gsd_native_acceptance as native

@unittest.skipUnless(os.name == "posix", "Native runner requires POSIX process groups")
class NativeLogRedactionTests(unittest.TestCase):
    def test_fixture_is_removed_before_log_and_later_summary_are_saved(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "xcodebuild.log"
            secret = "fixture-password-unit-test-431"
            output = native.run([sys.executable, "-c",
                "print('::add-mask::" + secret + "'); print('Type " + secret + "')"], log)
            self.assertNotIn(secret, output)
            self.assertNotIn(secret, log.read_text())
            summary = Path(folder) / "summary.json"
            native.run([sys.executable, "-c", "print('" + secret + "')"], summary)
            self.assertNotIn(secret, summary.read_text())

    def test_failure_log_is_also_redacted(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "failed.log"
            secret = "fixture-password-unit-test-432"
            with self.assertRaises(RuntimeError):
                native.run([sys.executable, "-c",
                    "print('::add-mask::" + secret + "'); raise SystemExit(9)"], log)
            self.assertNotIn(secret, log.read_text())

    def test_timeout_cannot_leave_a_raw_artifact(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "timeout.log"
            secret = "fixture-password-unit-test-433"
            with self.assertRaises(subprocess.TimeoutExpired):
                native.run([sys.executable, "-u", "-c",
                    "import time; print('::add-mask::" + secret + "'); time.sleep(3)"], log, timeout=1)
            self.assertNotIn(secret, log.read_text())
            self.assertEqual(list(Path(folder).iterdir()), [log])

class NativeProfileSelectionTests(unittest.TestCase):
    """Dispatch-policy fixtures only; no simulator, account, or XCTest is launched."""
    def exercise(self, arguments):
        calls = []
        devices = {family: {"name": family, "identifier": "fixture-" + family}
                   for family in ("iPhone", "iPad")}
        inventory = {"runtimes": [{"isAvailable": True,
            "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2",
            "version": "27.2", "buildversion": "24B8117"}]}
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            products = root / "DD/Build/Products"
            products.mkdir(parents=True)
            (products / "fixture.xctestrun").write_text("not executed")
            created = []

            def fake_run(args, log, timeout=120, env=None, check=True):
                calls.append({"args": args, "timeout": timeout, "env": env})
                log.parent.mkdir(parents=True, exist_ok=True)
                value = ""
                if args[:3] == ["xcrun", "simctl", "list"]:
                    value = json.dumps(inventory)
                elif args[:3] == ["xcrun", "simctl", "create"]:
                    value = f"00000000-0000-0000-0000-{len(created) + 1:012d}"
                    created.append(value)
                elif args[:2] == ["xcodebuild", "test-without-building"]:
                    names = [a.rsplit("/", 1)[-1] for a in args if a.startswith("-only-testing:")]
                    value = "\n".join(f"Test Case 'GSDCloudReleaseUITests.{name}' passed" for name in names)
                log.write_text(value)
                return value

            argv = ["native", "--derived-data", str(root / "DD"), "--output", str(root / "out"),
                    "--runtime-build", "24B8117", *arguments]
            with mock.patch.object(native, "run", side_effect=fake_run), \
                    mock.patch.object(native, "devices_for_runtime", return_value=devices), \
                    mock.patch.object(sys, "argv", argv), contextlib.redirect_stdout(io.StringIO()):
                native.main()
            receipt = json.loads((root / "out/native-ui-receipt.json").read_text())
            return receipt, calls, created

    def test_default_still_requires_all_four_profiles_and_thirteen_cases(self):
        receipt, calls, created = self.exercise([])
        self.assertTrue(receipt["passed"])
        self.assertEqual(receipt["profile"], "native-release")
        self.assertEqual([(r["family"], r["language"]) for r in receipt["runs"]],
                         [(f, l) for f in ("iPhone", "iPad") for l in ("en", "he")])
        self.assertEqual(sum(len(r["selectedTests"]) for r in receipt["runs"]), 13)
        self.assertEqual(len(set(created)), 4)
        self.assertEqual([c["timeout"] for c in calls if c["args"][:2] == ["xcodebuild", "test-without-building"]],
                         [1200, 1200, 1200, 1800])

    def test_one_profile_remains_partial_and_keeps_cases_timeouts_and_cleanup(self):
        base = ["test01LocalizedNavigationEditorChartsAndRTL", "test03LocalizedWidgetView",
                "test04LocalizedHanlinProvidersAndChatGPTAccount"]
        cloud = "test02CloudChangesArriveAfterClosedAppAndLocalChangesUpload"
        for family in ("iPhone", "iPad"):
            for language in ("en", "he"):
                with self.subTest(family=family, language=language):
                    receipt, calls, created = self.exercise(["--family", family, "--language", language])
                    self.assertFalse(receipt["passed"])
                    self.assertEqual(receipt["profile"], "native-release-partial")
                    self.assertEqual(len(receipt["runs"]), 1)
                    run = receipt["runs"][0]
                    is_cloud = (family, language) == ("iPad", "he")
                    self.assertEqual(run["selectedTests"], base + ([cloud] if is_cloud else []))
                    self.assertEqual(run["cloudRoundTrip"], is_cloud)
                    self.assertEqual(run["commandTimeoutSeconds"], 1800 if is_cloud else 1200)
                    self.assertEqual(len(created), 1)
                    self.assertTrue(any(c["args"] == ["xcrun", "simctl", "shutdown", created[0]] for c in calls))
                    self.assertTrue(any(c["args"] == ["xcrun", "simctl", "delete", created[0]] for c in calls))

    def test_language_only_never_claims_full_acceptance(self):
        for language, count in [("en", 6), ("he", 7)]:
            with self.subTest(language=language):
                receipt, _, _ = self.exercise(["--language", language])
                self.assertFalse(receipt["passed"])
                self.assertEqual(receipt["profile"], "native-release-partial")
                self.assertEqual(len(receipt["runs"]), 2)
                self.assertEqual(sum(len(r["selectedTests"]) for r in receipt["runs"]), count)


if __name__ == "__main__":
    unittest.main()
