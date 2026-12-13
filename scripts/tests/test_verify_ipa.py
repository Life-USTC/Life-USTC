import importlib.util
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import call, patch

SCRIPT = Path(__file__).resolve().parents[1] / "verify_ipa.py"
SPEC = importlib.util.spec_from_file_location("verify_ipa", SCRIPT)
ipa = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ipa)


class VerifyIPATests(unittest.TestCase):
    build = "20261203.164512"

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.payload = Path(temp.name) / "Payload"
        self.app = self.payload / "Life-USTC.app"
        self.widget = self.app / "PlugIns" / "Widget iOS.appex"
        self.widget.mkdir(parents=True)
        self.write(self.app, "dev.tiankaima.Life-USTC")
        self.write(self.widget, "dev.tiankaima.Life-USTC.Widget")
        command = patch.object(ipa.subprocess, "run")
        self.command = command.start()
        self.addCleanup(command.stop)

    def write(self, bundle, identifier, version="3.0.0"):
        info = {
            "CFBundleIdentifier": identifier,
            "CFBundleVersion": self.build,
            "CFBundleShortVersionString": version,
        }
        (bundle / "Info.plist").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))

    def test_verifies_both_bundles(self):
        ipa.verify_payload(self.payload, self.build)
        command = ["/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2"]
        self.assertEqual(self.command.call_args_list, [
            call([*command, self.app], check=True),
            call([*command, self.widget], check=True),
        ])

    def test_rejects_missing_or_extra_widgets(self):
        self.widget.rename(self.widget.with_suffix(".unavailable"))
        with self.assertRaisesRegex(ValueError, "found 0"):
            ipa.verify_payload(self.payload, self.build)
        self.widget.mkdir()
        (self.widget.parent / "extra.appex").mkdir()
        with self.assertRaisesRegex(ValueError, "found 2"):
            ipa.verify_payload(self.payload, self.build)

    def test_rejects_wrong_identifier_or_version(self):
        self.write(self.widget, "other.widget")
        with self.assertRaisesRegex(ValueError, "identifier"):
            ipa.verify_payload(self.payload, self.build)
        self.write(self.widget, "dev.tiankaima.Life-USTC.Widget", version="3.0.1")
        with self.assertRaisesRegex(ValueError, "same nonempty version"):
            ipa.verify_payload(self.payload, self.build)

    def test_rejects_stale_build_and_signature_failure(self):
        with self.assertRaisesRegex(ValueError, "Expected build"):
            ipa.verify_payload(self.payload, "20261203.164511")
        self.command.side_effect = [None, subprocess.CalledProcessError(1, "codesign")]
        with self.assertRaises(subprocess.CalledProcessError):
            ipa.verify_payload(self.payload, self.build)
