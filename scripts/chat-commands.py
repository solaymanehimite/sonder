#!/usr/bin/env python3
"""Local operations for the notch chat command picker."""

import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

spec = importlib.util.spec_from_file_location("notch_chats", Path(__file__).with_name("notch-chats.py"))
sessions = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sessions)


def emit(**values):
    print(json.dumps(values, ensure_ascii=False), flush=True)


def pi_path():
    path = shutil.which("pi") or str(Path.home() / ".local/bin/pi")
    if not Path(path).is_file():
        raise RuntimeError("Pi isn't installed.")
    return path


def models():
    result = subprocess.run([pi_path(), "--list-models"], capture_output=True,
                            text=True, timeout=30)
    if result.returncode:
        raise RuntimeError("Couldn't load models.")
    entries = []
    for row in result.stdout.splitlines()[1:]:
        columns = row.split()
        if len(columns) >= 2:
            entries.append({"id": columns[0] + "/" + columns[1],
                            "name": columns[1], "provider": columns[0]})
    emit(items=entries)


def session_path(session_id):
    if not re.fullmatch(r"notch-[0-9]+-[0-9]+", session_id):
        raise RuntimeError("Invalid chat session.")
    return sessions.find_session(session_id)


def rpc(session_id, model, thinking, command):
    args = [pi_path(), "--mode", "rpc", "--session-dir", str(sessions.session_dir()),
            "--session-id", session_id, "--no-extensions", "--no-mcp", "--no-skills",
            "--no-context-files"]
    if model:
        args.extend(["--model", model])
    if thinking:
        args.extend(["--thinking", thinking])
    result = subprocess.run(args, input=json.dumps({"id": "notch-command", **command}) + "\n",
                            capture_output=True, text=True, cwd=Path.home(),
                            timeout=180 if command["type"] == "compact" else 30)
    for line in result.stdout.splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event.get("id") == "notch-command" and event.get("type") == "response":
            if not event.get("success"):
                raise RuntimeError(str(event.get("error") or "Command failed."))
            emit(data=event.get("data") or {})
            return
    raise RuntimeError("Pi stopped before completing the command.")


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else ""
    if action == "models":
        models()
    elif action == "copy" and len(sys.argv) == 3:
        subprocess.run(["wl-copy", "--", sys.argv[2]], check=True, timeout=8)
        emit(message="Copied the last answer.")
    elif action == "name" and len(sys.argv) == 4:
        session_id, name = sys.argv[2:4]
        if session_path(session_id):
            return sessions.command_rename(session_id, name)
        emit(message="Name saved with the next message: " + name)
    elif action in ("compact", "session", "export") and len(sys.argv) in (5, 6):
        session_id, model, thinking = sys.argv[2:5]
        path = session_path(session_id)
        if not path:
            raise RuntimeError("Send a message before using this command.")
        if action == "compact":
            instructions = sys.argv[5].strip() if len(sys.argv) == 6 else ""
            rpc(session_id, model, thinking,
                {"type": "compact", **({"customInstructions": instructions} if instructions else {})})
        elif action == "session":
            rpc(session_id, model, thinking, {"type": "get_session_stats"})
        else:
            directory = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "quickshell/notch-pi-exports"
            directory.mkdir(parents=True, exist_ok=True)
            output = directory / (session_id + ".html")
            rpc(session_id, model, thinking,
                {"type": "export_html", "outputPath": str(output)})
            # The RPC reply above is printed as a separate JSON line; this line
            # gives the UI the saved path as well.
            emit(path=str(output))
    else:
        raise RuntimeError("Unknown chat command.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        emit(error=str(error))
        sys.exit(1)
