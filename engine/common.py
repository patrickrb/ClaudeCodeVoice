"""Shared paths and settings for Claude Code Voice.

Source lives in this repo; runtime state (model, venv, settings, last reply,
pid files) lives in ~/.claude/tts (override with CLAUDE_VOICE_HOME).
"""
from __future__ import annotations

import os
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
RUNTIME = Path(os.environ.get("CLAUDE_VOICE_HOME", Path.home() / ".claude" / "tts"))
CONFIG = RUNTIME / "config"
LAST = RUNTIME / "last"              # reply.md, reply.txt, prompt.txt, summary.txt, podcast.jsonl, mode
SPEAKING = RUNTIME / "speaking.pid"  # worker process group (generation + playback)
PLAYER = RUNTIME / "afplay.pid"      # the clip playing right now (skip / pause act on it)
PAUSED = RUNTIME / "paused"
PHASE = RUNTIME / "phase"            # "Summarizing…" / "Writing podcast…" while preparing
LOG = RUNTIME / "worker.log"
VENV_PY = RUNTIME / "venv" / "bin" / "python"
MODEL = RUNTIME / "kokoro-v1.0.onnx"
VOICES_BIN = RUNTIME / "voices-v1.0.bin"
TTS = REPO / "bin" / "tts"
SPEAK = REPO / "engine" / "speak.py"
PROMPTS = REPO / "prompts"

DEFAULTS = {
    "AUTO": "summary",          # what plays when a reply arrives: summary | full | off
    "AUTO_BEFORE_MUTE": "summary",
    "SUMMARY_MIN_WORDS": "70",  # replies shorter than this are read in full
    "VOICE": "af_heart",
    "SPEED": "1.1",
    "PODCAST_HOST": "am_michael",
    "PODCAST_EXPERT": "af_heart",
    "PODCAST_WORDS": "450",     # about three minutes
    "SUMMARY_MODEL": "haiku",
    "PODCAST_MODEL": "sonnet",
    "ENGINE": "kokoro",         # kokoro | say
    "CLAUDE_BIN": "",           # set by install.sh; found on PATH otherwise
    "SAY_VOICE": "Samantha",
}

VOICES = {
    "af_heart": "American woman, warm", "af_bella": "American woman, bright",
    "af_nicole": "American woman, soft", "am_michael": "American man, steady",
    "am_fenrir": "American man, deep", "am_puck": "American man, lively",
    "bf_emma": "British woman", "bm_george": "British man, formal", "bm_fable": "British man, light",
}


def read_config() -> dict[str, str]:
    out = dict(DEFAULTS)
    try:
        for line in CONFIG.read_text().splitlines():
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.split("=", 1)
                out[k.strip()] = v.strip()
    except OSError:
        pass
    return out


def write_config(key: str, value: str) -> None:
    lines = CONFIG.read_text().splitlines() if CONFIG.exists() else []
    for i, line in enumerate(lines):
        if line.startswith(f"{key}="):
            lines[i] = f"{key}={value}"
            break
    else:
        lines.append(f"{key}={value}")
    CONFIG.write_text("\n".join(lines) + "\n")


def lang_for(voice: str) -> str:
    return "en-gb" if voice.startswith("b") else "en-us"


def speed() -> float:
    try:
        return min(2.0, max(0.5, float(read_config()["SPEED"])))
    except ValueError:
        return 1.1


def alive(pidfile: Path) -> int | None:
    try:
        pid = int(pidfile.read_text())
        os.kill(pid, 0)
        return pid
    except (OSError, ValueError):
        return None
