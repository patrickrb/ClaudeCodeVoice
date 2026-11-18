#!/usr/bin/env python3
"""Claude Code Stop hook: save Claude's last reply and play it (summary, full or off).

Saves the raw reply, a speakable version and the user's prompt to ~/.claude/tts/last/,
then runs `tts auto`, which returns at once and plays in the background.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

if os.environ.get("CLAUDE_VOICE_CHILD"):  # our own headless summary/podcast calls
    sys.exit(0)

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "engine"))
from common import LAST, TTS  # noqa: E402

try:
    payload = json.load(sys.stdin)
except Exception:
    sys.exit(0)


def entries(path: str) -> list[dict]:
    try:
        lines = Path(path).read_text().splitlines()
    except OSError:
        return []
    out = []
    for raw in lines:
        try:
            out.append(json.loads(raw))
        except ValueError:
            pass
    return out


def text_of(entry: dict) -> str:
    content = entry.get("message", {}).get("content", "")
    if isinstance(content, str):
        return content
    if any(isinstance(b, dict) and b.get("type") == "tool_result" for b in content):
        return ""
    return "\n".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")


log = entries(payload.get("transcript_path", ""))
reply = payload.get("last_assistant_message") or next(
    (t for e in reversed(log) if e.get("type") == "assistant" and (t := text_of(e)).strip()), "")
prompt = next((t for e in reversed(log)
               if e.get("type") == "user" and not e.get("isMeta") and (t := text_of(e)).strip()), "")
prompt = re.sub(r"<(system-reminder|command-[a-z]+|local-command-[a-z]+)>.*?</\1>", "", prompt, flags=re.S).strip()[:3000]
if not isinstance(reply, str) or not reply.strip():
    sys.exit(0)


def speakable(md: str) -> str:
    text = re.sub(r"```.*?```", " ", md, flags=re.S)                                   # code blocks
    text = "\n".join(l for l in text.splitlines() if not l.lstrip().startswith("|"))   # tables
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)                               # links -> label
    text = re.sub(r"https?://\S+", "", text)                                           # bare URLs
    text = re.sub(r"`([^`]*)`", r"\1", text)                                           # inline code
    text = re.sub(r"(\*\*|__|\*|_)(?=\S)(.+?)(?<=\S)\1", r"\2", text)                  # bold / italic
    text = re.sub(r"^\s{0,3}#{1,6}\s*", "", text, flags=re.M)                          # headings
    text = re.sub(r"^\s*(?:[-*+]|\d+[.)])\s+", "", text, flags=re.M)                   # list markers
    text = re.sub(r"^\s*>\s?", "", text, flags=re.M)                                   # quotes
    text = text.replace("→", " to ").replace("—", ", ").replace("–", " to ").replace("…", "...")
    lines = [l.strip() for l in text.splitlines() if l.strip()]
    return "\n".join(l if l[-1] in ".!?:;," else l + "." for l in lines)  # pause between lines


LAST.mkdir(parents=True, exist_ok=True)
(LAST / "reply.md").write_text(reply)
(LAST / "reply.txt").write_text(speakable(reply))
(LAST / "prompt.txt").write_text(prompt)
for stale in ("summary.txt", "podcast.jsonl"):
    (LAST / stale).unlink(missing_ok=True)

subprocess.run([sys.executable, str(TTS), "auto"], timeout=8)
