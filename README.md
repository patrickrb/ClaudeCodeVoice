# Claude Code Voice

Hear Claude Code's replies instead of reading them. When Claude finishes a turn, a
Stop hook saves the reply and plays it in a natural local voice (Kokoro, running on
your Mac). By default you hear a short **summary**; one shortcut switches to the
**full reply**, and another turns it into a **two-voice podcast** that explains it.

## Install

```sh
./install.sh
```

Re-run it after pulling changes; it's idempotent. It downloads the Kokoro model once
(~340 MB) into `~/.claude/tts`, links the hook and the `tts` command to this repo, adds
the Stop hook to `~/.claude/settings.json`, and builds **Voice Controls.app** (menu bar)
into `~/Applications`, set to open at login.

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
- Runtime (not in git): `~/.claude/tts/` (config, model, venv, `last/`, `worker.log`, `hotkeys.json`)
