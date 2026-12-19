#!/usr/bin/env python3
"""Stream one turn of a private notch conversation from the Pi CLI to QML."""

import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

child = None


def emit(kind, value="", **fields):
    print(json.dumps({"type": kind, "value": value, **fields}, ensure_ascii=False), flush=True)


def stop_child(_signum, _frame):
    if child is not None and child.poll() is None:
        os.killpg(child.pid, signal.SIGTERM)
    sys.exit(1)


def main():
    global child
    if len(sys.argv) != 6 or not re.fullmatch(r"notch-[0-9]+-[0-9]+", sys.argv[1]):
        emit("error", "Pi couldn't start. Try again.")
        return 1

    pi = shutil.which("pi") or str(Path.home() / ".local/bin/pi")
    if not Path(pi).is_file():
        emit("error", "Pi isn't installed. Install the Pi CLI to use chat.")
        return 1

    session_dir = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "quickshell/notch-pi"
    session_dir.mkdir(parents=True, exist_ok=True)
    command = [
        pi, "--mode", "json", "--session-dir", str(session_dir),
        "--session-id", sys.argv[1], "--no-extensions", "--no-mcp",
        "--no-skills", "--no-context-files", "--system-prompt",
        "You are Pi, a desktop assistant. Answer in plain text, concisely and directly. "
        "You can use tools for requests that need them. When the user gives a local file "
        "path, read that file with your tools before answering. Do not modify files or run "
        "destructive commands unless the user explicitly asks. Avoid markdown formatting.",
        "--", sys.argv[2],
    ]
    model, thinking, name = sys.argv[3:6]
    if model:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:/+@-]{0,180}", model):
            emit("error", "Invalid model selection.")
            return 1
        command[1:1] = ["--model", model]
    if thinking:
        if thinking not in ("off", "minimal", "low", "medium", "high", "xhigh", "max"):
            emit("error", "Invalid thinking level.")
            return 1
        command[1:1] = ["--thinking", thinking]
    if name:
        command[1:1] = ["--name", re.sub(r"[\r\n]+", " ", name).strip()[:120]]
    diagnostics = tempfile.TemporaryFile(mode="w+t", encoding="utf-8")
    try:
        child = subprocess.Popen(
            command, cwd=Path.home(), stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=diagnostics,
            text=True, encoding="utf-8", bufsize=1, start_new_session=True,
        )
    except OSError:
        diagnostics.close()
        emit("error", "Pi couldn't start. Check the Pi installation.")
        return 1

    saw_text = False
    failure = False
    tools_started = {}
    for line in child.stdout:
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        if event.get("type") == "message_update":
            update = event.get("assistantMessageEvent") or {}
            if update.get("type") == "text_delta":
                delta = update.get("delta", "")
                if delta:
                    emit("text", delta)
                    saw_text = True
        elif event.get("type") == "tool_execution_start":
            call_id = event.get("toolCallId", "")
            name = event.get("toolName", "Tool")
            args = event.get("args") or {}
            detail = str(args.get("path") or args.get("command") or "").strip()
            tools_started[call_id] = time.monotonic()
            emit("tool_start", name, id=call_id, detail=detail[:90])
        elif event.get("type") == "tool_execution_end":
            call_id = event.get("toolCallId", "")
            elapsed = event.get("durationMs")
            if elapsed is None and call_id in tools_started:
                elapsed = round((time.monotonic() - tools_started[call_id]) * 1000)
            tools_started.pop(call_id, None)
            emit("tool_end", event.get("toolName", "Tool"), id=call_id,
                 durationMs=elapsed, isError=bool(event.get("isError")))
        elif event.get("type") == "message_end":
            message = event.get("message") or {}
            if message.get("role") == "assistant" and message.get("stopReason") in ("error", "aborted"):
                failure = True
        elif event.get("type") == "agent_settled":
            failure = failure or event.get("aborted", False)

    exit_code = child.wait()
    diagnostics.seek(0)
    stderr = diagnostics.read()
    diagnostics.close()
    if exit_code or failure or not saw_text:
        if stderr:
            print(stderr[-1200:], file=sys.stderr)
        emit("error", "Pi couldn't answer. Try again.")
        return 1
    emit("done")
    return 0


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, stop_child)
    sys.exit(main())
