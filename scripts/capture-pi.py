#!/usr/bin/env python3
"""Capture the full screen and print the screenshot path."""

import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import uuid

child = None


def stop_child(_signum, _frame):
    if child is not None and child.poll() is None:
        os.killpg(child.pid, signal.SIGTERM)
    sys.exit(1)


def run(command, timeout):
    global child
    child = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             text=True, start_new_session=True)
    try:
        stdout, stderr = child.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        os.killpg(child.pid, signal.SIGTERM)
        child.wait()
        raise
    result = child.returncode, stdout, stderr
    child = None
    return result


def main():
    try:
        directory = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "quickshell/notch-pi-attachments"
        directory.mkdir(parents=True, exist_ok=True)
        destination = directory / f"screenshot-{uuid.uuid4().hex[:12]}.png"
        capture_code, _, _ = run(
            ["grim", str(destination)], timeout=30)
        if capture_code != 0:
            destination.unlink(missing_ok=True)
            print(json.dumps({"error": "Couldn't capture the full screen."}), flush=True)
            return 1
        print(json.dumps({"path": str(destination)}), flush=True)
        return 0
    except (OSError, subprocess.TimeoutExpired):
        print(json.dumps({"error": "Couldn't capture the full screen."}), flush=True)
        return 1


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, stop_child)
    sys.exit(main())
