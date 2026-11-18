#!/bin/sh
# Remove Claude Code Voice for the current user.
#   ./uninstall.sh              remove everything, including ~/.claude/tts (model, settings)
#   ./uninstall.sh --keep-data  keep ~/.claude/tts so a reinstall is quick and keeps your settings
set -eu
RT="$HOME/.claude/tts"
KEEP=0
[ "${1:-}" = "--keep-data" ] && KEEP=1

"$HOME/.local/bin/tts" stop 2>/dev/null || true
pkill -x VoiceControls 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/io.github.patrickrb.voicecontrols.plist" \
      "$HOME/Library/LaunchAgents/local.voicecontrols.plist"

# Take our Stop hook out of ~/.claude/settings.json (other hooks untouched; backup kept).
PY="$RT/venv/bin/python"
[ -x "$PY" ] || PY="$(command -v python3)"
"$PY" - "$HOME/.claude/settings.json" <<'PYEOF'
import json, shutil, sys
from pathlib import Path

path = Path(sys.argv[1])
if not path.exists():
    sys.exit(0)
data = json.loads(path.read_text() or "{}")
stop = data.get("hooks", {}).get("Stop", [])
for group in stop:
    group["hooks"] = [h for h in group.get("hooks", []) if "speak-reply.py" not in str(h.get("command", ""))]
stop[:] = [g for g in stop if g.get("hooks")]
if not stop:
    data.get("hooks", {}).pop("Stop", None)
shutil.copy2(path, path.with_name("settings.json.bak-voice-uninstall"))
path.write_text(json.dumps(data, indent=2) + "\n")
PYEOF

rm -f "$HOME/.claude/hooks/speak-reply.py" "$HOME/.local/bin/tts" "$HOME/.local/bin/shh"
rm -rf "$HOME/Applications/Voice Controls.app"
if [ -d "/Applications/Voice Controls.app" ]; then
  rm -rf "/Applications/Voice Controls.app" 2>/dev/null || \
    echo "To remove the app from /Applications: sudo rm -rf '/Applications/Voice Controls.app'"
fi
if [ -d "/Library/Application Support/ClaudeCodeVoice" ]; then
  echo "To remove the installer's shared files: sudo rm -rf '/Library/Application Support/ClaudeCodeVoice'" \
       "&& sudo pkgutil --forget io.github.patrickrb.claudecodevoice"
fi
# The PATH line install.sh may have added to ~/.zprofile
if grep -qs 'Added by Claude Code Voice' "$HOME/.zprofile"; then
  sed -i '' '/# Added by Claude Code Voice (tts command)/,+1d' "$HOME/.zprofile"
fi
[ "$KEEP" = 1 ] || rm -rf "$RT"
echo "Claude Code Voice removed.$([ "$KEEP" = 1 ] && echo " Kept $RT.")"
