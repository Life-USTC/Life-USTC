import importlib.util
import os
import tempfile
import unittest
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "diagnose_catalog_stall.py"
SPEC = importlib.util.spec_from_file_location("diagnostics", SCRIPT)
diagnostics = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(diagnostics)

PROCESS = (
    "  2001 /Users/runner/Library/Developer/CoreSimulator/Devices/A/data/Containers/"
    "Bundle/Application/B/Life-USTC.app/Life-USTC UI_TEST_SKIP_ONBOARDING "
    "-AppleLanguages (en-US) -AppleLocale en_US"
)
SAMPLE = """
Process: secret
    99 Thread_874   DispatchQueue_1: com.apple.main-thread (serial)
    + 99 Exam.body.getter  (in Life-USTC.debug.dylib) + 65 [0x1529ab] /private/exam.swift
    +   60 WidgetCenter.reloadAllTimelines()  (in WidgetKit) + 80 [0x123abc]
    +   39 WidgetCenter.reloadAllTimelines()  (in WidgetKit) + 57 [0x239bee]
    +     39 untrusted filename (in unknown)
    +     39 /private/path (in SwiftUI)
    +     39 symbol at 0x1356 (in SwiftUI)
    99 Thread_881 DispatchQueue_2: com.apple.other-thread (serial)
    + 99 otherThreadFunction  (in Foundation)
"""


class DiagnosticTests(unittest.TestCase):
    def test_only_one_owned_catalog_app(self):
        self.assertEqual(diagnostics.catalog_pid("123 /bin/sh\n" + PROCESS, "A"), 2001)
        for bad in [
            PROCESS.replace("CoreSimulator", "Applications"),
            PROCESS.replace("Devices/A", "Devices/B"),
            PROCESS.replace("Life-USTC.app", "Other.app"),
            PROCESS.replace("UI_TEST_SKIP_ONBOARDING", ""),
            PROCESS.replace("-AppleLanguages", ""),
            PROCESS.replace("-AppleLocale", ""),
            PROCESS + "\n" + PROCESS.replace("2001", "2002"),
        ]:
            self.assertIsNone(diagnostics.catalog_pid(bad, "A"))

    def test_only_main_thread_symbol_counts(self):
        self.assertEqual(diagnostics.main_thread_counts(SAMPLE), {
            "Life-USTC.debug.dylib Exam.body.getter": 99,
            "WidgetKit WidgetCenter.reloadAllTimelines()": 99,
        })
        self.assertFalse(diagnostics.main_thread_counts(SAMPLE.replace("main-thread", "other-thread")))

    def test_raw_sample_never_appears_in_output_or_artifacts(self):
        def capture(arguments, **options):
            self.assertEqual(options["stdout"], diagnostics.subprocess.DEVNULL)
            self.assertEqual(options["stderr"], diagnostics.subprocess.DEVNULL)
            arguments[-1].write_text(SAMPLE)

        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, RUNNER_TEMP=directory):
            output = StringIO()
            with patch.object(diagnostics.subprocess, "run", side_effect=capture), redirect_stdout(output):
                diagnostics.summarize(2001)
            self.assertFalse(list(Path(directory).iterdir()))
            self.assertIn("Exam.body.getter", output.getvalue())
            self.assertNotRegex(output.getvalue(), "private|secret|otherThread|0x|Thread_")

    def test_waits_for_stalled_back_and_ignores_other_inputs(self):
        messages = [
            '    t =     0.13s Tap "Calendar" Button',
            '    t =   317.29s Tap "BackButton" Button',
            '    t =   317.29s     Wait for dev.tiankaima.Life-USTC to idle',
            '    t =   317.75s     Synthesize event',
            '    t =   318.82s Waiting 10.0s for "subscription_42" Button to exist',
        ]
        with patch.object(diagnostics.threading, "Timer") as timer:
            diagnostics.monitor(messages)
            timer.assert_called_once_with(15, diagnostics.diagnose)
            timer.return_value.start.assert_called_once()
            timer.return_value.cancel.assert_called_once()
