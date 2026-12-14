import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


class LocalBuildTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.parent = Path(directory.name).resolve()
        self.repo = self.parent / "checkout with spaces"
        self.tools = self.parent / "tools"
        self.tools.mkdir()
        (self.tools / "dirname").symlink_to(shutil.which("dirname"))
        scripts = self.repo / "scripts"
        scripts.mkdir(parents=True)
        self.build = scripts / "build.sh"
        shutil.copy(Path(__file__).parents[1] / "build.sh", self.build)
        self.stub(scripts / "prepare-client-core.sh")
        self.stub(self.tools / "xcodegen")
        self.stub(self.tools / "xcodebuild", 'echo "Xcode output"')

    def stub(self, path, command=""):
        path.write_text(
            "#!/bin/bash\n"
            '[[ "$PWD" == "$REPO" ]] || exit 2\n'
            'tool="${0##*/}"\n'
            'echo "$tool $*" >> commands\n'
            f"{command}\n"
            'if [[ "$tool" == "$FAIL" ]]; then exit 23; fi\n'
        )
        path.chmod(0o755)

    def run_build(self, fail=""):
        return subprocess.run(
            [str(self.build)], check=False, cwd=self.parent, capture_output=True, text=True,
            env={"PATH": str(self.tools), "REPO": str(self.repo), "FAIL": fail},
        )

    def install_formatter(self):
        self.stub(self.tools / "xcbeautify", 'read -r line && echo "formatted: $line"')

    def test_plain_debug_build_from_another_directory(self):
        result = self.run_build()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "Xcode output\n")
        calls = (self.repo / "commands").read_text().splitlines()
        self.assertEqual([line.rstrip() for line in calls], [
            "prepare-client-core.sh", "xcodegen",
            "xcodebuild -project Life-USTC.xcodeproj -scheme Life-USTC -configuration Debug -quiet build",
        ])

    def test_editor_configuration_without_formatter(self):
        self.stub(self.tools / "xcode-build-server")
        result = self.run_build()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "Xcode output\n")
        self.assertIn(
            "xcode-build-server config -project Life-USTC.xcodeproj -scheme Life-USTC\n",
            (self.repo / "commands").read_text(),
        )

    def test_formatter_without_editor_configuration(self):
        self.install_formatter()
        result = self.run_build()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "formatted: Xcode output\n")

    def test_failure_propagates_through_each_step_including_the_pipeline(self):
        self.stub(self.tools / "xcode-build-server")
        self.install_formatter()
        self.assertEqual(self.run_build().returncode, 0)
        for tool in ["prepare-client-core.sh", "xcodegen", "xcode-build-server", "xcodebuild", "xcbeautify"]:
            with self.subTest(tool=tool):
                result = self.run_build(fail=tool)
                self.assertEqual(result.returncode, 23, result.stderr)
                if tool == "xcodebuild":
                    self.assertEqual(result.stdout, "formatted: Xcode output\n")
