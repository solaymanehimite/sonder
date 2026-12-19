#!/usr/bin/env python3
"""List, load, rename, and delete private notch Pi chat sessions."""

import json
import os
import re
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path

SESSION_ID_RE = re.compile(r"^notch-[0-9]+-[0-9]+$")


def emit(payload):
    print(json.dumps(payload, ensure_ascii=False), flush=True)


def session_dir():
    return Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "quickshell/notch-pi"


def parse_line(line):
    try:
        entry = json.loads(line)
    except (ValueError, TypeError):
        return None
    return entry if isinstance(entry, dict) else None


def read_entries(path):
    entries = []
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                entry = parse_line(line)
                if entry is not None:
                    entries.append(entry)
    except OSError:
        return None
    return entries


def find_session(session_id):
    if not SESSION_ID_RE.fullmatch(session_id or ""):
        return None
    directory = session_dir()
    suffix = "_" + session_id + ".jsonl"
    try:
        matches = sorted(directory.glob("*.jsonl"))
    except OSError:
        return None
    for path in matches:
        if path.name.endswith(suffix):
            return path
    return None


def text_content(content):
    if isinstance(content, str):
        return content.strip()
    if not isinstance(content, list):
        return ""
    parts = []
    for block in content:
        if isinstance(block, dict) and block.get("type") == "text":
            text = block.get("text")
            if isinstance(text, str) and text:
                parts.append(text)
    return " ".join(parts).strip()


def timestamp_iso(value):
    if isinstance(value, (int, float)):
        try:
            return datetime.fromtimestamp(value / 1000, timezone.utc).isoformat().replace("+00:00", "Z")
        except (ValueError, OverflowError):
            return ""
    return value if isinstance(value, str) else ""


def parse_session(path):
    entries = read_entries(path)
    if not entries or entries[0].get("type") != "session":
        return None

    header = entries[0]
    session_id = header.get("id")
    if not isinstance(session_id, str) or not session_id:
        return None

    name = ""
    preview = ""
    updated = timestamp_iso(header.get("timestamp"))
    user_count = 0
    messages = []
    assistant = None

    def flush_assistant():
        nonlocal assistant
        if assistant is not None:
            text = assistant["text"].strip()
            if text or assistant["tools"]:
                assistant["text"] = text
                messages.append(assistant)
        assistant = None

    for entry in entries[1:]:
        if entry.get("type") == "session_info":
            entry_name = entry.get("name")
            name = entry_name.strip() if isinstance(entry_name, str) else ""
            continue
        if entry.get("type") != "message":
            continue

        message = entry.get("message")
        if not isinstance(message, dict):
            continue
        role = message.get("role")
        if role in ("user", "assistant"):
            updated_at = timestamp_iso(message.get("timestamp")) \
                or timestamp_iso(entry.get("timestamp"))
            if updated_at:
                updated = updated_at

        if role == "user":
            text = text_content(message.get("content"))
            if not text:
                continue
            flush_assistant()
            user_count += 1
            if not preview:
                preview = " ".join(text.split())[:160]
            messages.append({"role": "user", "text": text})
        elif role == "assistant":
            if assistant is None:
                assistant = {"role": "assistant", "text": "", "tools": []}
            content = message.get("content")
            if not isinstance(content, list):
                continue
            for block in content:
                if not isinstance(block, dict):
                    continue
                if block.get("type") == "text":
                    text = block.get("text")
                    if isinstance(text, str) and text:
                        assistant["text"] += ("\n\n" if assistant["text"] else "") + text
                elif block.get("type") == "toolCall":
                    arguments = block.get("arguments") or {}
                    detail = ""
                    if isinstance(arguments, dict):
                        detail = str(arguments.get("path") or arguments.get("command") or "").strip()
                    label = str(block.get("name") or "Tool")
                    if detail:
                        label += "  " + detail[:90]
                    assistant["tools"].append({
                        "id": str(block.get("id") or ""),
                        "text": label,
                        "running": False,
                    })
        elif role == "toolResult":
            if assistant is None:
                continue
            call_id = str(message.get("toolCallId") or "")
            for note in assistant["tools"]:
                if note["id"] != call_id:
                    continue
                if message.get("isError"):
                    note["text"] += "  Failed"
                duration = message.get("durationMs")
                if isinstance(duration, (int, float)):
                    if duration < 1000:
                        note["text"] += "  " + str(round(duration)) + "ms"
                    else:
                        note["text"] += "  " + format(duration / 1000, ".1f") + "s"
                break

    flush_assistant()

    return {
        "id": session_id,
        "name": name,
        "preview": preview,
        "updated": updated,
        "messageCount": user_count,
        "messages": messages,
    }


def list_sessions():
    directory = session_dir()
    try:
        paths = sorted(directory.glob("*.jsonl"))
    except OSError:
        paths = []
    sessions = []
    for path in paths:
        parsed = parse_session(path)
        if parsed is None:
            continue
        sessions.append({
            "id": parsed["id"],
            "name": parsed["name"],
            "preview": parsed["preview"],
            "updated": parsed["updated"],
            "messageCount": parsed["messageCount"],
        })
    sessions.sort(key=lambda session: session.get("updated") or "", reverse=True)
    return sessions


def command_list():
    emit(list_sessions())
    return 0


def command_load(session_id):
    path = find_session(session_id)
    if path is None:
        emit({"error": "Chat not found."})
        return 1
    parsed = parse_session(path)
    if parsed is None:
        emit({"error": "Couldn't read this chat."})
        return 1
    emit({
        "id": parsed["id"],
        "name": parsed["name"],
        "messages": parsed["messages"],
    })
    return 0


def command_rename(session_id, name):
    path = find_session(session_id)
    if path is None:
        emit({"error": "Chat not found."})
        return 1
    entries = read_entries(path)
    if entries is None:
        emit({"error": "Couldn't read this chat."})
        return 1

    existing_ids = {entry.get("id") for entry in entries if isinstance(entry.get("id"), str)}
    entry_id = uuid.uuid4().hex[:8]
    while entry_id in existing_ids:
        entry_id = uuid.uuid4().hex[:8]

    parent_id = None
    for entry in reversed(entries):
        value = entry.get("id")
        if isinstance(value, str) and value:
            parent_id = value
            break

    clean_name = re.sub(r"[\r\n]+", " ", name or "").strip()[:120]
    entry = {
        "type": "session_info",
        "id": entry_id,
        "parentId": parent_id,
        "timestamp": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
        "name": clean_name,
    }
    try:
        needs_newline = False
        try:
            with open(path, "rb") as handle:
                handle.seek(0, os.SEEK_END)
                if handle.tell() > 0:
                    handle.seek(-1, os.SEEK_END)
                    needs_newline = handle.read(1) != b"\n"
        except OSError:
            pass
        with open(path, "a", encoding="utf-8") as handle:
            if needs_newline:
                handle.write("\n")
            handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
    except OSError:
        emit({"error": "Couldn't rename this chat."})
        return 1
    emit({"ok": True, "id": session_id, "name": clean_name})
    return 0


def command_delete(session_id):
    path = find_session(session_id)
    if path is None:
        emit({"error": "Chat not found."})
        return 1
    try:
        path.unlink()
    except OSError:
        emit({"error": "Couldn't delete this chat."})
        return 1
    emit({"ok": True, "id": session_id})
    return 0


def main():
    if len(sys.argv) < 2:
        emit({"error": "Missing command."})
        return 1
    command = sys.argv[1]
    if command == "list":
        return command_list()
    if command == "load" and len(sys.argv) == 3:
        return command_load(sys.argv[2])
    if command == "rename" and len(sys.argv) == 4:
        return command_rename(sys.argv[2], sys.argv[3])
    if command == "delete" and len(sys.argv) == 3:
        return command_delete(sys.argv[2])
    emit({"error": "Invalid chat command."})
    return 1


if __name__ == "__main__":
    sys.exit(main())
