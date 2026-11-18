#!/bin/sh
# Install or update Claude Code Voice for the current user. Safe to re-run.
#
#   ./install.sh                      build the menu bar app from source into ~/Applications
#   ./install.sh --app PATH.app       use an already-built app (the .pkg installer does this)
#   ./install.sh --no-open            don't (re)start the menu bar app at the end
#
# What it sets up (all per user):
#   ~/.claude/tts/            runtime: Python 3.12, voice engine, Kokoro model, settings, state
#   ~/.claude/hooks/speak-reply.py   the Stop hook (a link into this folder)
#   ~/.claude/settings.json   adds the Stop hook (backup: settings.json.bak-voice)
#   ~/.local/bin/tts, shh     command-line controls
#   Voice Controls.app        menu bar app, opened at login
set -eu

SRC="$(cd "$(dirname "$0")" && pwd)"
RT="$HOME/.claude/tts"
APP=""
OPEN=1
while [ $# -gt 0 ]; do
  case "$1" in
    --app) APP="$2"; shift 2 ;;
    --no-open) OPEN=0; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
step() { printf '==> %s\n' "$*"; }

if [ "$(uname -m)" != "arm64" ]; then
  echo "Claude Code Voice needs an Apple Silicon Mac (its voice engine has no Intel build)." >&2
  exit 1
fi
mkdir -p "$RT/last" "$HOME/.claude/hooks" "$HOME/.local/bin" "$HOME/Library/LaunchAgents"

# ---------------------------------------------------------------- 1. Python + voice engine
PBS_TAG=20261110
PBS_FILE="cpython-3.12.16%2B${PBS_TAG}-aarch64-apple-darwin-install_only_stripped.tar.gz"
PBS_SHA=2f11b8aa3726bdbd87dd9eb76568412faddf4f47e26913fa45d6a2e424972acd
if [ ! -x "$RT/venv/bin/python" ]; then
  if [ ! -x "$RT/python/bin/python3" ]; then
    step "Downloading Python 3.12 (25 MB)"
    tmp="$(mktemp -d)"
    curl -fsSL -o "$tmp/python.tgz" \
      "https://github.com/astral-sh/python-build-standalone/releases/download/$PBS_TAG/$PBS_FILE"
    echo "$PBS_SHA  $tmp/python.tgz" | shasum -a 256 -c --quiet
    tar -xzf "$tmp/python.tgz" -C "$RT"   # -> $RT/python
    rm -rf "$tmp"
  fi
  "$RT/python/bin/python3" -m venv "$RT/venv"
fi
PY="$RT/venv/bin/python"
step "Installing the voice engine"
"$PY" -m pip install -q --disable-pip-version-check -r "$SRC/requirements.lock"

B=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0
if [ ! -f "$RT/kokoro-v1.0.onnx" ] || [ ! -f "$RT/voices-v1.0.bin" ]; then
  step "Downloading the Kokoro voice model (340 MB)"
  for f in kokoro-v1.0.onnx voices-v1.0.bin; do
    if [ ! -f "$RT/$f" ]; then
      curl -fsSL -o "$RT/$f.part" "$B/$f"
      mv "$RT/$f.part" "$RT/$f"
    fi
  done
fi
printf '%s  %s\n%s  %s\n' \
  7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5 "$RT/kokoro-v1.0.onnx" \
  bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d "$RT/voices-v1.0.bin" \
  | shasum -a 256 -c --quiet

# ---------------------------------------------------------------- 2. Settings
if [ ! -f "$RT/config" ]; then
  step "Writing settings"
  OLD="$HOME/.claude/hooks/speak.conf"   # from the first version
  get() { [ -f "$OLD" ] && sed -n "s/^$1=//p" "$OLD" | tail -1 || true; }
  VOICE="$(get KOKORO_VOICE)"
  SPEED="$(get KOKORO_SPEED)"
  AUTO=summary
  [ -f "$HOME/.claude/hooks/.tts-off" ] && AUTO=off
  cat > "$RT/config" <<CONF
# Claude Code Voice settings. Change them here, with \`tts\`, or from the menu bar app.
# What plays when a reply arrives: summary | full | off
AUTO=$AUTO
AUTO_BEFORE_MUTE=summary
# Replies shorter than this many words are read in full instead of summarized.
SUMMARY_MIN_WORDS=70
# Narrator voice and pace (tts voices lists voices; 1.0 natural, 1.2 brisk).
VOICE=${VOICE:-af_heart}
SPEED=${SPEED:-1.1}
# Podcast cast and length (about 150 words per minute).
PODCAST_HOST=am_michael
PODCAST_EXPERT=af_heart
PODCAST_WORDS=450
# Claude models for summaries and podcast scripts (run through your Claude Code login).
SUMMARY_MODEL=haiku
PODCAST_MODEL=sonnet
# kokoro (local neural voice) or say (built-in macOS voice).
ENGINE=kokoro
SAY_VOICE=Samantha
CONF
  rm -f "$OLD" "$HOME/.claude/hooks/.tts-off"
fi

# Where Claude Code lives, so summaries work from the menu bar app too (its PATH is minimal).
CLAUDE_BIN=""
for c in "$(command -v claude 2>/dev/null || true)" "$HOME/.local/bin/claude" "$HOME/.claude/local/claude" \
         /opt/homebrew/bin/claude /usr/local/bin/claude "$HOME/.npm-global/bin/claude"; do
  if [ -n "$c" ] && [ -x "$c" ]; then CLAUDE_BIN="$c"; break; fi
done
"$PY" -c 'import sys; sys.path.insert(0, sys.argv[1]); from common import write_config; write_config("CLAUDE_BIN", sys.argv[2])' \
  "$SRC/engine" "$CLAUDE_BIN"
[ -n "$CLAUDE_BIN" ] || echo "    Note: Claude Code wasn't found. Full replies will work; summaries and podcasts need it."

# ---------------------------------------------------------------- 3. Hook and commands
step "Linking the hook and the tts command"
ln -sf "$SRC/hook/speak-reply.py" "$HOME/.claude/hooks/speak-reply.py"
for name in tts shh; do
  rm -f "$HOME/.local/bin/$name"   # may be a link into a repo; never write through it
done
cat > "$HOME/.local/bin/tts" <<EOF
#!/bin/sh
# Claude Code Voice controls (installed by $SRC/install.sh)
exec "$PY" "$SRC/bin/tts" "\$@"
EOF
cat > "$HOME/.local/bin/shh" <<EOF
#!/bin/sh
# Stop Claude Code Voice talking.
exec "$PY" "$SRC/bin/tts" stop
EOF
chmod 755 "$HOME/.local/bin/tts" "$HOME/.local/bin/shh"

# Make sure a new terminal finds ~/.local/bin (Claude Code's own installer uses it too).
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *)
    if ! grep -qs '\.local/bin' "$HOME/.zshrc" "$HOME/.zprofile" "$HOME/.bash_profile"; then
      printf '\n# Added by Claude Code Voice (tts command)\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$HOME/.zprofile"
      echo "    Added ~/.local/bin to your PATH in ~/.zprofile (open a new terminal to use tts)."
    fi ;;
esac

step "Adding the Stop hook to ~/.claude/settings.json"
"$PY" - "$HOME/.claude/settings.json" <<'PYEOF'
import json, shutil, sys
from pathlib import Path

path = Path(sys.argv[1])
command = '"$HOME/.claude/tts/venv/bin/python" "$HOME/.claude/hooks/speak-reply.py"'
text = path.read_text() if path.exists() else ""
try:
    data = json.loads(text) if text.strip() else {}
except ValueError as exc:
    sys.exit(f"~/.claude/settings.json isn't valid JSON ({exc}); fix it and run the installer again.")
before = json.dumps(data, sort_keys=True)
groups = data.setdefault("hooks", {}).setdefault("Stop", [])
found = False
for group in groups:
    for hook in group.get("hooks", []):
        if "speak-reply.py" in str(hook.get("command", "")):
            hook.update({"type": "command", "command": command, "timeout": 10})
            found = True
if not found:
    groups.append({"hooks": [{"type": "command", "command": command, "timeout": 10}]})
if json.dumps(data, sort_keys=True) != before:
    if path.exists():
        shutil.copy2(path, path.with_name("settings.json.bak-voice"))
    path.write_text(json.dumps(data, indent=2) + "\n")
PYEOF

# ---------------------------------------------------------------- 4. Menu bar app
if [ -z "$APP" ]; then
  APP="$HOME/Applications/Voice Controls.app"
  if ! command -v swiftc >/dev/null 2>&1; then
    echo "Building the menu bar app needs the Xcode Command Line Tools (xcode-select --install)," >&2
    echo "or install with the .pkg instead." >&2
    exit 1
  fi
  step "Building the menu bar app"
  pkill -x VoiceControls 2>/dev/null || true
  "$SRC/app/build.sh" "$APP" >/dev/null
fi
LABEL=io.github.patrickrb.voicecontrols
rm -f "$HOME/Library/LaunchAgents/local.voicecontrols.plist"   # first version's label
cat > "$HOME/Library/LaunchAgents/$LABEL.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>$APP</string></array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
if [ "$OPEN" = 1 ]; then
  pkill -x VoiceControls 2>/dev/null || true
  sleep 0.5
  open "$APP"
fi

step "Done. Claude Code Voice is installed."
echo "    Next Claude Code reply will be read aloud. Try: tts status   (shortcuts: ⌃⌥F full, ⌃⌥D podcast, ⌃⌥S stop)"
