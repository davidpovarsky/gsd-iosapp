import hashlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import install_hanlin_sdk as bootstrap


class BootstrapTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.host = Path(directory.name)
        self.installed = self.host / "Vendor/HanlinSDK/Scripts/SDK"
        self.files = {
            "install.py": b"original installer\n",
            "native_artifacts.py": b"original helper\n",
        }
        self.lock = {
            "revision": "a" * 40,
            "installerSHA256": hashlib.sha256(self.files["install.py"]).hexdigest(),
            "nativeArtifactsSHA256": hashlib.sha256(self.files["native_artifacts.py"]).hexdigest(),
        }

    def invoke(self, arguments, downloaded=None):
        (self.host / "HanlinSDK.lock.json").write_text(json.dumps(self.lock), encoding="utf-8")
        files = self.files if downloaded is None else downloaded

        def download(request, timeout):
            return io.BytesIO(files[request.full_url.rsplit("/", 1)[1]])

        def run(command):
            installer = Path(command[1])
            if installer.name == "install.py":
                self.assertEqual(command[2:], ["--host-root", str(self.host), *arguments])
                for name, data in self.files.items():
                    self.assertEqual(installer.with_name(name).read_bytes().replace(b"\r\n", b"\n"), data)
            return 0

        with patch.object(bootstrap, "HOST", self.host), \
                patch.object(bootstrap.sys, "argv", ["bootstrap.py", *arguments]), \
                patch.object(bootstrap, "urlopen", side_effect=download) as self.fetch, \
                patch.object(bootstrap.subprocess, "call", side_effect=run) as self.run:
            return bootstrap.main()

    def test_cold_install_verifies_both_files_from_the_same_revision(self):
        self.assertEqual(self.invoke(["--source-cache", str(self.host)]), 0)
        prefix = f"https://raw.githubusercontent.com/davidpovarsky/hanlin-ai/{self.lock['revision']}/Scripts/SDK/"
        self.assertEqual([call.args[0].full_url for call in self.fetch.call_args_list],
                         [prefix + name for name in self.files])
        install, sync = self.run.call_args_list
        self.assertEqual(Path(install.args[0][1]).name, "install.py")
        self.assertEqual(Path(sync.args[0][1]), self.host / "cloud/sync-hanlin-sdk.py")
        self.assertNotIn("--check", sync.args[0])

    def test_cold_install_never_runs_with_a_mismatched_helper(self):
        with self.assertRaisesRegex(RuntimeError, "native_artifacts.py"):
            self.invoke([], {**self.files, "native_artifacts.py": b"different helper"})
        self.run.assert_not_called()

    def test_check_accepts_verified_installed_files_with_crlf(self):
        self.installed.mkdir(parents=True)
        for name, data in self.files.items():
            (self.installed / name).write_bytes(data.replace(b"\n", b"\r\n"))
        self.assertEqual(self.invoke(["--check"]), 0)
        self.fetch.assert_not_called()
        install, sync = self.run.call_args_list
        self.assertEqual(Path(install.args[0][1]), self.installed / "install.py")
        self.assertIn("--check", sync.args[0])

    def test_check_cannot_run_without_the_installed_helper(self):
        self.installed.mkdir(parents=True)
        (self.installed / "install.py").write_bytes(self.files["install.py"])
        with self.assertRaisesRegex(RuntimeError, "before checking"):
            self.invoke(["--check"])
        self.fetch.assert_not_called()
        self.run.assert_not_called()

    def test_missing_helper_pin_does_not_download_or_execute(self):
        del self.lock["nativeArtifactsSHA256"]
        with self.assertRaisesRegex(ValueError, "nativeArtifactsSHA256"):
            self.invoke([])
        self.fetch.assert_not_called()
        self.run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
