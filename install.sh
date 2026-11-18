#!/bin/sh
# Install or update Claude Code Voice. Safe to re-run.
#   - runtime in ~/.claude/tts: Python venv + Kokoro model (downloaded once), settings, state
#   - links ~/.claude/hooks/speak-reply.py and ~/.local/bin/tts (+ shh) to this repo
#   - adds the Stop hook to ~/.claude/settings.json if missing
#   - builds "Voice Controls.app" into ~/Applications and opens it at login
set -e
REPO="$(cd "$(dirname "$0")" && pwd)"
RT="$HOME/.claude/tts"
mkdir -p "$RT/last" "$HOME/.claude/hooks" "$HOME/.local/bin" "$HOME/Library/LaunchAgents"

# 1. Python runtime + model
if [ ! -x "$RT/venv/bin/python" ]; then
  PY="$(command -v python3.14 || command -v python3.13 || command -v python3.12 || command -v python3)"
  "$PY" -m venv "$RT/venv"
  "$RT/venv/bin/pip" install -q --upgrade pip
fi
"$RT/venv/bin/pip" install -q kokoro-onnx soundfile
B=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0
[ -f "$RT/kokoro-v1.0.onnx" ] || curl -sSLf -o "$RT/kokoro-v1.0.onnx" "$B/kokoro-v1.0.onnx"
[ -f "$RT/voices-v1.0.bin" ] || curl -sSLf -o "$RT/voices-v1.0.bin" "$B/voices-v1.0.bin"
echo "7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5  $RT/kokoro-v1.0.onnx
bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d  $RT/voices-v1.0.bin" | shasum -a 256 -c --quiet

# 2. Settings (migrated from the first version's ~/.claude/hooks/speak.conf)
if [ ! -f "$RT/config" ]; then
  OLD="$HOME/.claude/hooks/speak.conf"
  get() { [ -f "$OLD" ] && sed -n "s/^$1=//p" "$OLD" | tail -1; }
  VOICE="$(get KOKORO_VOICE)"; SPEED="$(get KOKORO_SPEED)"
  AUTO=summary; [ -f "$HOME/.claude/hooks/.tts-off" ] && AUTO=off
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

# 3. Links into this repo
ln -sf "$REPO/hook/speak-reply.py" "$HOME/.claude/hooks/speak-reply.py"
ln -sf "$REPO/bin/tts" "$HOME/.local/bin/tts"
ln -sf "$HOME/.local/bin/tts" "$HOME/.local/bin/shh"

# 4. Stop hook
S="$HOME/.claude/settings.json"
[ -f "$S" ] || echo '{}' > "$S"
if ! grep -q 'speak-reply.py' "$S"; then
  cp "$S" "$S.bak-voice"
  jq '.hooks.Stop = ((.hooks.Stop // []) + [{"hooks":[{"type":"command","command":"$HOME/.claude/hooks/speak-reply.py","timeout":10}]}])' "$S.bak-voice" > "$S"
fi

# 5. Menu bar app, opened at login
"$REPO/app/build.sh"
cat > "$HOME/Library/LaunchAgents/local.voicecontrols.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>local.voicecontrols</string>
  <key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>$HOME/Applications/Voice Controls.app</string></array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
open "$HOME/Applications/Voice Controls.app"
echo "Claude Code Voice installed. Try: tts status"
