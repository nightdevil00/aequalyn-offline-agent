---
name: local-llm-plugin
description: Operate and extend the Local LLM Aequalyn plugin — Ollama / llama.cpp / OpenCode backends, its read-only + action tools, file access scopes, OpenCode question forms, and how to discover any machine's hardware and services.
---

# Local LLM plugin — agent skill

Read this before **driving, debugging, or extending** the `localLLM` plugin.
It is a real Aequalyn QuickShell plugin: a **GUI chat window** (a
`Quickshell.FloatingWindow` app window, like `aequalynfm`, never a layer
overlay) in front of up to three backends. Chat and model state stay local;
**web/news/git tools deliberately use the network only when the model calls
them**. This skill is machine-agnostic: **discover the host, never assume it.**

## 1. Discover the host first (do not hardcode machine facts)

Run these before making claims about hardware, models, or services:

```sh
# OS / desktop / shell
uname -sm; . /etc/os-release && echo "$PRETTY_NAME"
echo "$XDG_CURRENT_DESKTOP $WAYLAND_DISPLAY"; qs --version | head -1

# CPU / RAM / GPU / disk (the plugin's own read-only scanner)
sh <plugin-dir>/helper/detect-hardware.sh

# Backends and their versions (whichever exist)
command -v ollama llama-server llama-cli opencode python3 git curl wl-copy || true
ollama --version 2>/dev/null; ollama list 2>/dev/null
llama-server --version 2>/dev/null | head -1
opencode --version 2>/dev/null
opencode service status 2>/dev/null
opencode api get /api/model 2>/dev/null | python3 -c 'import json,sys;print(len(json.load(sys.stdin).get("data",[])))'

# Where things live
echo "HOME=$HOME  XDG_STATE_HOME=${XDG_STATE_HOME:-$HOME/.local/state}"
```

**Fit rule of thumb** (the plugin's `ModelCatalog.tier`/`fit` do this from the
scan): with a discrete GPU, the largest model whose file fits VRAM runs
fully GPU-offloaded; otherwise CPU offload needs ~1.25× the model size in
free RAM; disk needs size + headroom. Examples: ≥24 GB VRAM → 70B class,
≥12 GB → 14B, ≥8 GB → 8–9B, ≥4 GB → 4–7B, CPU-only with ≥16 GB RAM → 7–8B.
Never promise speed — VRAM/RAM/disk sizes and `num_ctx` all change it.
`--num_ctx` default is 8192; tool schemas + web/news results need room.

**GPU caveats vary by machine/build**: system `llama-server` GPU offload may
fail to load a model while CPU (`-ngl 0`) works — the plugin retries with CPU.
Ollama manages its own offload. Do not assume either is installed; detect it.

## 2. Where plugin things live (paths are relative to the user)

```
<repo>/                                   # plugin source of truth
├── plugins/localLLM/
│   ├── LocalLLM.qml                       # entry Scope, state, UI, agent loop
│   ├── ContextReader.qml                  # read/write/stat/run Process helpers
│   ├── DefaultTheme.qml, qmldir, SKILL.md
│   ├── js/Backend.js                      # HTTP, NDJSON/SSE, tools, OpenCode, scope checks
│   ├── js/ModelCatalog.js                 # suggestions, quantizations, fit/tier
│   ├── helper/detect-hardware.sh          # read-only hardware scan
│   ├── helper/read-context.sh             # read-only file/folder -> context
│   ├── helper/write-file.sh               # write with <file>.localLLM-bak backup
│   ├── helper/system-actions.sh           # report/cpu/memory/disk/applications
│   ├── helper/web.py                      # location/sources/search/fetch/news
│   └── widgets/LocalLLMButton.qml         # bar widget (also copied into the shell's bar/widgets/)
├── registration/                          # Plugins.js, PluginInfo.js, plugin.json, keybind, feeds
└── tools/check-load.sh                    # sandbox load check
```

Installed shell copy: `$XDG_CONFIG_HOME/quickshell` or `~/.config/quickshell`
(or `/usr/share/aequalyn/shell`). State through KitStore:
`${XDG_STATE_HOME:-$HOME/.local/state}/aequalyn/localLLM/settings.json` and
`chats.json` (persistent chat sessions; a chat may carry `ocSessionId`).
User news feeds: `~/.config/aequalyn/localLLM/news-feeds.json`.
Logs: newest `$XDG_RUNTIME_DIR/quickshell/by-id/*/log.qslog`.

## 3. Surface, input, IPC

- Toggle: a key chosen to be free in that machine's Hyprland config (the
  reference setup uses **Super + Shift + A**, registered in
  `~/.config/hypr/aequalyn/user.lua`; check with `hyprctl binds` before
  assigning), the **bar robot icon**, or `qs ipc call localLLM toggle`
  (`IpcHandler target:"localLLM"` — only `toggle` is an IPC function).
- Restart shell: `aequalyn-shell-restart` / `aequalyn-watchdog restart shell`.
  Verify with `sh <repo>/tools/check-load.sh` → `Configuration Loaded`.
- UI follows Aequalyn Settings: title bar with `ae-mark.svg`, 96px icon rail,
  page list, `Cc*` controls (`root:/settings/center`) on `Cc.theme`. Pages:
  **Chat · Sessions · Backend · Hardware · Model · Download · Workspace ·
  Editing · Actions · About**.
- Chat page has an **AGENT THINKING** strip between message list and composer:
  reasoning, steps, tool calls/results, question/answer events. Collapsible,
  auto-scrolls, copyable. Copy: per-bubble `⧉`, thinking `⧉`, question `⧉`,
  **Copy chat**. `Ctrl+Enter` send, `Ctrl+O` attach.

## 4. Backends — capabilities and how to detect them

1. **Ollama** (if installed): `GET /api/version`, `/api/tags`, `/api/ps`;
   streaming `POST /api/chat` (NDJSON: `message.content` + `message.thinking`,
   `message.tool_calls`, `think`, `options.num_ctx`); `POST /api/pull`;
   `POST /api/generate {keep_alive}` to load/unload. A systemd service may
   need the **root gate**; a user-owned `ollama serve` child is the fallback.
   Stop only processes the plugin started.
2. **llama.cpp** (if installed): spawn
   `llama-server -m <gguf> --host 127.0.0.1 --port 8080 -ngl N -c CTX --alias local`;
   `GET /health`, `/v1/models`; streaming `POST /v1/chat/completions`
   (SSE `data:`, `delta.content`, `reasoning_content`, `tool_calls`). GGUFs come
   from local files/URLs; Ollama blobs can be reused by magic-byte scan.
3. **OpenCode** (if installed): **no install, no model download, no service
   control needed** — it has its own models and service. Use the **`opencode
   api` CLI** for discovery/auth (a raw local HTTP call may return 401 Basic).
   `opencode api get /api/model` → whatever providers this user configured;
   one OpenCode session per chat; `prompt`, poll messages, `interrupt`.
   **Messages are newest-first**: baseline on the last message id before each
   prompt or an old greeting will be replayed as the answer.

Root is reachable only through pinned `needsRoot` actions via
`aequalyn-watchdog exec-root <id>` (install-ollama / install-llamacpp /
start-ollama / stop-ollama). Adjust package-manager argv per distro. **Never
`sudo`/`pkexec` from plugin QML.** Not every backend exists on every machine;
if none are installed, say so and offer install paths instead of pretending.

## 5. Tool catalog (advertised to the model where applicable)

Read tools (free, no confirmation):

| Tool | Params | Returns |
| --- | --- | --- |
| `read_file` | `path` | raw text of one granted file |
| `list_directory` | `path` | `ls -la` of a granted folder |
| `read_directory` | `path` | bounded text of files in a granted folder |
| `search_files` | `path`, `pattern` | `find -iname` results |
| `system_report` | — | OS/CPU/RAM/disk/GPU/top processes/session |
| `cpu_usage`, `memory_usage`, `disk_usage` | — | focused reports |
| `list_applications` | — | installed `.desktop` id/name/Exec |
| `list_webapps` | — | `aequalyn-webapp list --json` |
| `list_plugins` | — | plugin ids/labels + enabled list (`aequalyn-settings get .plugins`) |
| `list_wallpapers`, `list_themes` | — | installed/active wallpaper or theme |
| `list_windows` | — | `hyprctl clients` (verify a launch) |
| `web_search` | `query` | Bing RSS results (DDG lite is often captcha-blocked) |
| `read_website` | `url` | http(s) page as readable text / parsed feed |
| `local_news` | `region?` | RSS headlines+summaries; `auto` detects country from **timezone/locale** (e.g. `Europe/Bucharest` → RO) with world feeds as fallback |
| `news_sources` | — | curated + user feeds |
| `git_status` | `path` | read-only `git status --short` |

Write/edit tools (`editMode`: `off` | **`ask` default** | `allow`):

| Tool | Params | Notes |
| --- | --- | --- |
| `edit_file` | `path`, `old_string`, `new_string` | exact match must occur **once**; backup `.localLLM-bak`; diff shown for approval |
| `write_file` | `path`, `content` | full content; backup; approval |
| `create_directory` | `path` | `mkdir -p` inside a granted folder |

OS actions (`actionMode`: `off` | **`ask` default** | `allow`):
`open_website` (`url`, http(s) only), `open_webapp` (`name`),
`open_application` (`name`, validated against `.desktop`, then `gtk-launch`),
`set_plugin` (`id`, `enabled`), `set_wallpaper` (`path`, existing image),
`set_theme` (`id`, validated), `git_clone` (`url`, `dest?`, https only, no
overwrite, destination inside home/granted folder). GUI launches use
**`Quickshell.execDetached`** — a short-lived `Process` child gets torn down
and produces no window.

Agent loop (Ollama/llama.cpp): non-streaming tool rounds (max 8), read-only
tools on allowed paths, results as `role:"tool"`, then a streamed/type-out
answer. With **OpenCode**, its own agent/tools/permissions are used; our tools
aren't advertised there.

## 6. File access rules (independent of machine)

- Scopes: **`off`** (attached items only), **`workspace`** (granted items),
  **`ask`** (confirm each new path), **`home`** (read under `$HOME`).
- Writes only inside a **granted workspace item**; `home` is read-only for edits.
- Sensitive paths always refused: `.ssh`, `.gnupg`, `.aws`, `.kube`,
  keyrings, `.env`, `id_rsa`/`id_ed25519`, `*.pem`, `*.key`, `shadow`,
  `sudoers`, `.netrc`, `credentials`, `secret`, `.git`; helper re-checks too.
- `read-context.sh` skips VCS/build dirs, binaries (NUL sniff), bounds sizes;
  `write-file.sh` passes content as one argv (`printf '%s'`) — no injection,
  backup before overwrite. Tool results capped at ~6000 chars for `num_ctx`.

## 7. OpenCode question forms (important)

Poll `GET /api/session/{sid}/form` and `/permission`; show a **QUESTION card**
with fields/options/input and Allow/Reject. **Collect every field first**,
submit **once**: `POST .../form/{id}/reply
{"answer":{"q0":"Blue","q1":"Large"}}`. Permissions:
`POST .../permission/{id}/reply {"decision":"once|always|reject"}`.
Log question and answer in the thinking strip.

## 8. Verification and troubleshooting (symptoms, not machine facts)

- Verify: `sh <repo>/tools/check-load.sh` → `Configuration Loaded`; `qmllint
  <repo>/plugins/localLLM/LocalLLM.qml`; `qs ipc call localLLM toggle`; read the
  newest quickshell log for TypeErrors.
- `HTTP 400 "prompt is longer than context"` → raise **`numCtx`** (default
  8192) and keep the tool-result cap; tool schemas + feeds overflow small defaults.
- An old greeting replayed as the answer → OpenCode messages are newest-first;
  `_ocAfterId` must be the last id before the prompt.
- `npm EACCES` installing an LLM CLI → wrong/old package or global prefix;
  OpenCode needs no install, and local installs should not require root.
- `Target not found` → plugin missing from `Plugins.js` / `enabledPlugins`;
  register, enable, restart.
- No app window appearing → GUI launch used a `Process` child; use `execDetached`.
- Multi-field answers submitted empty → send all keys in one `Submit answers`.
- Chats lost on restart → KitStore `chats.json`; `restoreChats()` on load,
  `syncChat()` on every message.
- Bar icon says `TypeError` while plugin loads → guard `KitHost.get()` with
  `!!svc && !!svc.panel`.

## 9. Operating rules when you (an agent) use this plugin

1. Detect the host; never assume a GPU, backend, model, path, or keybind.
2. Ask before **any** write, launch, install, plugin/theme/wallpaper change, or
   git clone; keep `ask` modes as default.
3. Never touch sensitive paths or anything outside granted folders; never root
   outside the pinned gates.
4. Be honest about results: say "requested launch" if unverified; use
   `list_windows`. Inference is local; web/news/git are opt-in network tools.
5. Make GUI text read like Settings: short labels, plain words, `Cc.theme`
   colors, mono for keys/paths.
6. After editing QML, restart the shell and re-run the load check; confirm no
   errors in the live log.
7. To add a tool: pure helper or `Backend.js`, add to `TOOLS*` +
   `osReadTools`/`osActionTools` + permission path + `runOsTool`/`runOsAction`
   + a Settings-style UI row + **this skill**.
