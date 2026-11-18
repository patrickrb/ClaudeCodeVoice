"""Speak a stream of lines with Kokoro (local neural TTS), one line at a time.

stdin: JSON lines {"voice": "af_heart", "text": "..."}; plain text lines are spoken
in the default voice. Lines are synthesized as they arrive, so a podcast script that
is still being written starts playing straight away, and the next chunk is generated
while the current one plays. `tts skip` kills the current afplay; pace changes apply
from the next chunk.

usage: speak.py [DEFAULT_VOICE]
"""
from __future__ import annotations

import json
import queue
import re
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

import espeakng_loader
import soundfile as sf
from kokoro_onnx import Kokoro
from kokoro_onnx.config import EspeakConfig

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import MODEL, PLAYER, RUNTIME, VOICES_BIN, lang_for, read_config, speed  # noqa: E402


def espeak_config() -> EspeakConfig:
    """Point espeak-ng at its data through a short link.

    espeak-ng silently ignores a data path longer than ~160 characters and falls back
    to a path baked in at build time, which fails. The link keeps the path short
    however deep the venv is.
    """
    real = Path(espeakng_loader.get_data_path())
    link = RUNTIME / "espeak-ng-data"
    try:
        if not link.exists() or link.resolve() != real.resolve():
            link.unlink(missing_ok=True)
            link.symlink_to(real)
        return EspeakConfig(data_path=str(link))
    except OSError:
        return EspeakConfig(data_path=str(real))


default_voice = sys.argv[1] if len(sys.argv) > 1 else read_config()["VOICE"]
kokoro = Kokoro(str(MODEL), str(VOICES_BIN), espeak_config=espeak_config())
tmp = Path(tempfile.mkdtemp(prefix="cc-voice-"))
clips: "queue.Queue[Path | None]" = queue.Queue(maxsize=3)


def chunks_of(text: str, first: bool = False) -> list[str]:
    """Split a line into pieces of up to ~300 characters at sentence ends.

    The very first piece of a run is a single sentence so audio starts sooner.
    """
    out, cur = [], ""
    for s in re.split(r"(?<=[.!?;:])\s+", text.strip()):
        cap = 1 if first and not out else 300
        if cur and len(cur) + len(s) > cap:
            out.append(cur)
            cur = s
        else:
            cur = f"{cur} {s}".strip()
    if cur:
        out.append(cur)
    return out


def produce() -> None:
    n = 0
    for raw in sys.stdin:
        raw = raw.strip()
        if not raw:
            continue
        voice, text = default_voice, raw
        try:
            item = json.loads(raw)
            if isinstance(item, dict):
                voice, text = item.get("voice") or default_voice, str(item.get("text", ""))
        except ValueError:
            pass
        for chunk in chunks_of(text, first=n == 0):
            try:
                samples, rate = kokoro.create(chunk, voice=voice, speed=speed(), lang=lang_for(voice))
            except Exception:
                continue
            path = tmp / f"{n:05d}.wav"
            n += 1
            sf.write(path, samples, rate)
            clips.put(path)
    clips.put(None)


threading.Thread(target=produce, daemon=True).start()
try:
    while (path := clips.get()) is not None:
        player = subprocess.Popen(["afplay", str(path)])
        PLAYER.write_text(str(player.pid))
        player.wait()
        path.unlink(missing_ok=True)
finally:
    PLAYER.unlink(missing_ok=True)
    for f in tmp.glob("*"):
        f.unlink(missing_ok=True)
    tmp.rmdir()
