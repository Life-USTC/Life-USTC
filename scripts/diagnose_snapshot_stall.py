"""Summarize the demo's main thread after Fastlane stops making progress.

Used only by the manual Screenshots diagnostic. The raw sample and process
arguments never enter the job log, snapshot logs or an uploaded artifact.
"""

import os
import re
import signal
import subprocess
import sys
import tempfile
import time
from collections import Counter
from pathlib import Path

APP = re.compile(r"^\s*(\d+)\s+/\S*/CoreSimulator/Devices/\S*/Life-USTC\.app/Life-USTC (.*)$")
FRAME = re.compile(
    r"^[ +!|:\t]*(\d+)\s+([A-Za-z_@$+-][A-Za-z0-9_@$#.,():<> ?&\[\]+-]*?)\s+"
    r"\(in (Life-USTC(?:\.debug\.dylib)?|SwiftUI(?:Core)?|UIKitCore|SwiftData|"
    r"CoreData|(?:Core)?Foundation|WidgetKit|AttributeGraph|lib\w+\.dylib)\)"
)


def demo_pid(processes):
    matches = []
    for line in processes.splitlines():
        match = APP.fullmatch(line)
        if match and {"UI_TEST_RESET_ONBOARDING", "-FASTLANE_SNAPSHOT", "-ui_testing"} <= set(match[2].split()):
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
    print(f"Snapshot stalled. Found {len(counts)} distinct main-thread symbols.")
    for name, count in counts.most_common(60):
        print(f"{count:5} {name[:200]}")


def monitor():
    print("Watching for demo screenshot stalls.")
    logs = Path.home() / "Library/Logs/snapshot"
    sampled = set()
    last_log = None
    last_progress = time.monotonic()
    while True:
        time.sleep(5)
        current = max((path.stat().st_mtime_ns for path in logs.glob("*.log")), default=None)
        if current != last_log:
            last_log, last_progress = current, time.monotonic()
        if current is None or time.monotonic() - last_progress < 20:
            continue
        processes = subprocess.check_output(
            ["/bin/ps", "-axww", "-o", "pid=,command="], text=True, errors="replace"
        )
        pid = demo_pid(processes)
        if pid is None or pid in sampled:
            continue
        sampled.add(pid)
        try:
            summarize(pid)
        except (OSError, subprocess.SubprocessError):
            print("Unable to sample the demo app during this stall.")


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    monitor()
