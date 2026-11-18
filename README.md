# Claude Code Voice

Hear Claude Code's replies instead of reading them. When Claude finishes a turn, a
Stop hook saves the reply and plays it in a natural local voice (Kokoro, running on
your Mac). By default you hear a short **summary**; one shortcut switches to the
**full reply**, and another turns it into a **two-voice podcast** that explains it.

## Install

**From the installer (easiest, and what to share):** open `ClaudeCodeVoice-<version>.pkg`
and click through. It needs an Apple Silicon Mac on macOS 14+, Claude Code installed and
signed in, and an internet connection (setup downloads about 450 MB and takes a few
minutes). The menu bar app goes in `/Applications`; everything else is per user.

The package isn't signed with an Apple Developer ID, so macOS blocks it the first time:
open it, click **Done**, then go to **System Settings → Privacy & Security**, scroll to
the message about ClaudeCodeVoice and click **Open Anyway**.

**From source:** `./install.sh` (needs the Xcode Command Line Tools to build the app).
Re-run it after pulling changes; it's idempotent.

Either way, setup:
- downloads a pinned, checksum-verified Python 3.12 and the Kokoro voice model into `~/.claude/tts`
- adds the Stop hook to `~/.claude/settings.json` (other hooks kept; backup in `settings.json.bak-voice`)
- installs the `tts` and `shh` commands in `~/.local/bin`
- installs **Voice Controls.app** and opens it at login

Setup log for the installer: `~/Library/Logs/ClaudeCodeVoice-install.log`.

**Uninstall:** `./uninstall.sh` (or `"/Library/Application Support/ClaudeCodeVoice/uninstall.sh"`
after a .pkg install). Add `--keep-data` to keep the model and settings.

## Build the installer

```sh
installer/build-pkg.sh        # -> dist/ClaudeCodeVoice-<VERSION>.pkg (about 100 KB)
```

Bump `VERSION` first. To sign and avoid the Gatekeeper step, set
`SIGN_APP="Developer ID Application: …"` and `SIGN_PKG="Developer ID Installer: …"`, then
notarize the .pkg with `xcrun notarytool submit … --wait` and `xcrun stapler staple`.

## Use

| Shortcut | Command | What it does |
|---|---|---|
| ⌃⌥F | `tts full` | Read the whole reply (stops a summary or podcast first) |
| ⌃⌥D | `tts podcast` | Podcast about the reply: a host asks, an expert explains |
| (menu) | `tts summary` | Read the summary |
| ⌃⌥R | `tts replay` | Play the last reply again, same mode |
| ⌃⌥S | `tts stop` / `shh` | Stop, including anything still being prepared |
| ⌃⌥N | `tts skip` | Skip to the next line |
| ⌃⌥P | `tts pause` | Pause / resume |
| ⌃⌥= / ⌃⌥- | `tts faster` / `tts slower` | Pace, from the next line |
| ⌃⌥M | `tts mute` | No automatic reading; shortcuts still work |

Inside Claude Code, prefix a command with `!` (e.g. `! tts full`). Change shortcuts in
the app's **Keyboard Shortcuts…** window. Other settings: `tts mode summary|full|off`,
`tts voice NAME`, `tts host NAME`, `tts expert NAME`, `tts voices`, `tts status`, or
edit `~/.claude/tts/config`.

## How it works

```
Stop hook ──> ~/.claude/tts/last/{reply.md, reply.txt, prompt.txt}
          └─> tts auto ──> worker (own process group) ──> speak.py ──> afplay
                              │ summary: Haiku, streamed by sentence
                              │ podcast: Sonnet, streamed by line (HOST:/EXPERT:)
                              └ full:    the reply with markdown stripped
```

- **Speech** is fully local: `engine/speak.py` reads JSON lines `{"voice", "text"}` from
  stdin and synthesizes each as it arrives, generating the next clip while one plays.
- **Summaries and podcast scripts** come from headless `claude -p` on your Claude Code
  login: no extra API key, and the text goes only where the conversation already went.
  The child runs with hooks, tools, MCP servers and session saving off, plus
  `CLAUDE_VOICE_CHILD=1`, so it can't trigger the Stop hook again.
- Summaries and podcasts are cached per reply, so replays start instantly.
- Replies under `SUMMARY_MIN_WORDS` (70) are read in full; summarizing them is slower
  than just reading them.
- Prompts are in `prompts/`; edit them to change tone or length.

Typical time to first audio on an M4 Pro: full reply ~2 s, summary ~4 s, podcast ~3 s.

## Files

- `hook/speak-reply.py`: the Stop hook
- `bin/tts`: command line and background worker
- `engine/speak.py`, `engine/common.py`: Kokoro playback and shared settings
- `prompts/summary.md`, `prompts/podcast.md`
- `app/main.swift`, `app/build.sh`: the menu bar app (Carbon hotkeys, no Accessibility permission)
- `install.sh`, `uninstall.sh`, `requirements.lock` (pinned voice engine packages)
- `installer/`: .pkg build script, pre/post-install scripts, installer pages
- Runtime (not in git): `~/.claude/tts/` (config, model, venv, `last/`, `worker.log`, `hotkeys.json`)
