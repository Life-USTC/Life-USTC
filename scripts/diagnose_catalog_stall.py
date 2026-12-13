"""Print aggregate app symbols only when the fixture navigation stalls.

The unfiltered XCTest stream, app arguments and raw sample are private to
this simulator job. The unchanged xcresult retains the actual test evidence.
"""

import os
import re
import subprocess
import sys
import tempfile
import threading
from collections import Counter
from pathlib import Path

APP = re.compile(r"^\s*(\d+)\s+/\S*/CoreSimulator/Devices/\S*/Life-USTC\.app/Life-USTC (.*)$")
FRAME = re.compile(
    r"^[ +!|:\t]*(\d+)\s+([A-Za-z_@$+-][A-Za-z0-9_@$#.,():<> ?&\[\]+-]*?)\s+"
    r"\(in (Life-USTC(?:\.debug\.dylib)?|SwiftUI(?:Core)?|UIKitCore|SwiftData|"
    r"CoreData|(?:Core)?Foundation|WidgetKit|AttributeGraph|lib\w+\.dylib)\)"
)


def catalog_pid(processes, device):
    matches = []
    for line in processes.splitlines():
        match = APP.fullmatch(line)
        if not match or f"/CoreSimulator/Devices/{device}/" not in line.split()[1]:
            continue
        if {"-AppleLanguages", "-AppleLocale", "UI_TEST_SKIP_ONBOARDING"} <= set(match[2].split()):
            matches.append(int(match[1]))
    return matches[0] if len(matches) == 1 else None


def main_thread_counts(sample):
    counts = Counter()
    main = False
    for line in sample.splitlines():
        if re.match(r"^\s*\d+ Thread_", line):
            if main:
                break
            main = "com.apple.main-thread" in line
        elif main:
            match = FRAME.match(line)
            if match and "0x" not in match[2]:
                counts[f"{match[3]} {match[2]}"] += int(match[1])
    return counts


def summarize(pid):
    with tempfile.TemporaryDirectory(dir=os.environ["RUNNER_TEMP"]) as directory:
        target = Path(directory) / "sample.txt"
        subprocess.run(
            ["/usr/bin/sample", str(pid), "1", "5", "-file", target],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20, check=True,
        )
        counts = main_thread_counts(target.read_text(errors="replace"))
    print(f"Catalog navigation stalled. Found {len(counts)} distinct main-thread symbols.")
    for name, count in counts.most_common(100):
        print(f"{count:5} {name[:200]}")


def diagnose():
    try:
        processes = subprocess.check_output(
            ["/bin/ps", "-axww", "-o", "pid=,command="], text=True, errors="replace", timeout=5
        )
        pid = catalog_pid(processes, os.environ["TEST_DEVICE_ID"])
        if pid is None:
            print("No unique owned catalog app found.")
            return
        summarize(pid)
    except (OSError, subprocess.SubprocessError):
        print("Unable to sample the catalog app during this stall.")


def monitor(lines):
    # Start a timer at Back and cancel it when XCTest checks the parent.
    timer = None
    try:
        for line in lines:
            if not re.match(r"^\s*t\s*=\s*[\d.]+s\s+", line):
                continue
            if 'Tap "BackButton" Button' in line:
                if timer is not None:
                    timer.cancel()
                print("Catalog Back event started.")
                timer = threading.Timer(15, diagnose)
                timer.start()
            elif timer is not None and ("Waiting 10.0s for" in line or "Tear Down" in line):
                timer.cancel()
                timer = None
                print("Catalog Back event returned.")
    finally:
        if timer is not None:
            timer.cancel()


if __name__ == "__main__":
    monitor(sys.stdin)
