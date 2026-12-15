"""Verify the exported IPA before forwarding it to another job."""

import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path


def only(directory, pattern):
    matches = list(directory.glob(pattern))
    if len(matches) != 1:
        raise ValueError(f"Expected one {pattern} in {directory.name}, found {len(matches)}")
    return matches[0]


def verify_payload(payload, build):
    app = only(payload, "*.app")
    widget = only(app / "PlugIns", "*.appex")
    versions = set()
    for bundle, identifier in (
        (app, "dev.tiankaima.Life-USTC"),
        (widget, "dev.tiankaima.Life-USTC.Widget"),
    ):
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        if info.get("CFBundleIdentifier") != identifier:
            raise ValueError(f"Unexpected identifier for {bundle.name}")
        if not build or info.get("CFBundleVersion") != build:
            raise ValueError(f"Expected build {build!r} for {identifier}")
        versions.add(info.get("CFBundleShortVersionString"))
        subprocess.run(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2", bundle],
            check=True,
        )
    if len(versions) != 1 or not all(versions):
        raise ValueError("The app and widget must have the same nonempty version")
    print(f"Verified app and widget version {versions.pop()}")
    print(f"Build number: {build}")


if __name__ == "__main__":
    ipa = only(Path.cwd(), "*.ipa")
    with tempfile.TemporaryDirectory() as destination:
        subprocess.run(["/usr/bin/ditto", "-x", "-k", ipa, destination], check=True)
        verify_payload(Path(destination) / "Payload", sys.argv[1])
