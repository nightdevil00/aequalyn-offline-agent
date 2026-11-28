# Local LLM — Aequalyn plugin (`localLLM`)

A **real, working** Aequalyn QuickShell plugin giving you a **GUI chat window
for a fully local LLM** — no console, no chat/log upload. Inference is local;
**web/news/git tools deliberately use the network only when you ask them to.**
QML + QtQuick on `127.0.0.1`, following `shell/PLUGINS.md`.

Built against `quickshell 0.3.2` / Qt 6.12; verified live on Aequalyn with
**Ollama 0.40.18 + `qwen3.5:4b`** and **llama.cpp `llama-server`** on a real
NVIDIA machine. **Configuration Loaded**, no QML errors, no binding loops;
real streaming chat + real read-only file access verified end-to-end.

![Local LLM GUI preview](screenshots/preview.png)

> **Market submission:** a Store-ready bundle lives in
> `market/aequalyn-plugin-localllm/`, with the compliance report and remaining
> decisions in `docs/MARKET-COMPLIANCE.md`. The original `plugins/localLLM/`
> stays the full-featured, built-in-style plugin.

---

## Requirements → what actually happens

### 1. Install Llama.cpp or Ollama — real
- Backend toggle `Ollama` / `llama.cpp`.
- Detects `command -v ollama` / `command -v llama-server`, shows `installed`,
  version (`GET /api/version`), systemd `ollama.service` state.
- **Install** runs a **pinned root action through the Aequalyn root gate**:
  `aequalyn-watchdog exec-root install-ollama|install-llamacpp`
  (`pacman -S ollama` / `pacman -S llama.cpp`, argv, no shell; user confirms).
  Ollama has a **non-root fallback** (`curl … ollama.com/install.sh | sh`);
  llama.cpp can be a package or a source build. **A plugin never uses
  `pkexec`/`sudo` itself.**

### 2. Start the service(s) — real
- **Ollama**: if already healthy, no-op; else **root-gated `systemctl start
  ollama`** (`start-ollama`) **and** a **user-mode fallback**: own a child
  `ollama serve`, then **health-poll `GET /api/version`**. **Stop** kills the
  owned child + root-gated `systemctl stop ollama`. We only ever stop what we
  started (`Component.onDestruction`).
- **llama.cpp**: own a child
  `llama-server -m <gguf> --host 127.0.0.1 --port <port> -ngl <N> -c <ctx> --alias local`;
  health-poll `GET /health`; **respawn `-ngl 0` (CPU) if GPU offload doesn't
  come up**; stop kills the child. `-ngl`/`-c` exposed. Port `127.0.0.1:11434`
  (Ollama) / `127.0.0.1:8080` (llama.cpp), overridable.
- System-service vs user-mode, Ollama vs llama.cpp, nothing forced.

### 3. Download + load a model based on hardware — real
- **Real hardware scan** (`helper/detect-hardware.sh`, read-only):
  `nproc`, `/proc/cpuinfo`, `/proc/meminfo`, **`nvidia-smi`** / `rocm-smi` /
  `lspci`, `df` on the model dir → CPU, cores, RAM, GPU, **VRAM**, disk.
  → **recommended tier** (`Catalog.tier`, e.g. "4-7B-class · GPU + CPU").
- **Real model list** from the backend: Ollama `GET /api/tags`; llama.cpp
  `GET /v1/models` + scan `.gguf`/`GGUF`-magic files (incl. reuse of Ollama
  GGUF blobs; `mmproj` skipped) in the models dir + `~/.ollama/models/blobs`.
- **Curated suggestions** (`Catalog.SUGGESTIONS`, popular models + rough sizes)
  + **fit check** (`fits GPU` / `CPU offload` / `too big`, VRAM/RAM/disk).
- **Quantization** picker (`Q4_K_M`/`Q5_K_M`/`Q8_0`/`F16` + size factor).
- **Download**: Ollama `POST /api/pull` **NDJSON progress** (status,
  completed/total, digest; cancel via abort); llama.cpp **`curl` a GGUF URL**
  into the models dir; `ollama pull` equivalent shown. **auto-loads** on finish.
- **Load/Unload**: Ollama `POST /api/generate {keep_alive}` (`30m` / `0`);
  `GET /api/ps` shows loaded + VRAM; llama.cpp (re)starts server on the GGUF;
  choosing a model auto-warms it. **Persistence** (`KitStore`).
- A **model is auto-picked** if none explicitly loaded; Ollama loads on demand.

### 4. Prompt + see result — real streaming
- **Real local inference**; nothing simulated.
- **Ollama**: `POST /api/chat` `stream:true`, **NDJSON**; parses `message.content`
  **and `message.thinking`** (thinking tokens shown separately; `think` toggle);
  captures `eval_count`/`eval_duration` → **tok/s**. Verified: `PONG`, `PLATYPUS`.
- **llama.cpp**: `POST /v1/chat/completions` `stream:true`, **SSE** `data:`;
  parses `choices[].delta.content` + `reasoning_content`, `[DONE]`, `event:`,
  keepalives. Verified.
- **Stop** (abort XHR), **Clear**, chat history, your/assistant turns,
  model + time, **system prompt**, temperature, max tokens, empty state,
  `Ctrl+Enter`. Persisted backend/scope/workspace/model.

**Chats are NOT lost on shell restart.** Every conversation is saved to
`chats.json` (`KitStore`) and restored on load; multiple sessions with
auto-titles; **＋ New**, chat switcher, per-chat delete, **Clear**; survives
`aequalyn-shell-restart`.

### 5. Add files and folders — real
- **＋ Add file… / ＋ Add folder…** (native `FileDialog`/`FolderDialog`),
  per-item **grant toggle**, remove, **attach `@`** to a message, **real
  `stat`/`find`** sizes + file counts, **attachments on messages**,
  **📎/📁** in the composer, `@ granted`. Persisted.

### 6. Model accesses your files/folders — OpenCode-style, real, read-only
- **Scope**: `off` / `workspace only (granted)` / `ask each time` / `whole home
  (read-only)`. Per-item grant. 
- **Permission tri-state**: read-only `allow`/`ask`/`deny`; **`ask` shows a
  confirmation dialog** (“Allow read access? … Deny / Allow once”); not-granted
  paths return an error to the model; **sensitive paths always denied**
  (`.ssh`, `.gnupg`, `.aws`, `.kube`, keyrings, `.env`, `id_rsa`, `*.pem`,
  `*.key`, `shadow`, `sudoers`, `.netrc`, `credentials`, `secret`, …).
- **Real read-only reading** (`helper/read-context.sh` + `ContextReader.qml`):
  reads UTF-8 text, **skips `.git`/node_modules/build dirs, binaries, sensitive
  files**, bounded per-file + total; **never writes**; `timeout`. **Context
  injection**: attached items + granted workspace + a system note are sent.
- **Real read-only agent tool loop** (OpenCode-style) when scope ≠ off:
  advertises `read_file`, `list_directory`, `read_directory`, `search_files`;
  runs **non-streaming tool rounds** (Ollama `message.tool_calls`, llama.cpp
  OpenAI `tool_calls`), executes read-only tools on **allowed paths only**,
  feeds results back (`role:"tool"`), then a **final answer**; `maxRounds`.
  Works with tool-capable models (e.g. qwen3.5 `tools`). Verified: model read a
  granted file and answered `PLATYPUS` with nothing attached.
- Aequalyn **sandbox**: reads only through explicitly granted paths; nothing
  written; `sandbox: true` runs it out-of-process (theme/`KitHost`/bare IPC
  don't cross that boundary).

---

## Layout

```
offline-agent/
├── README.md
├── plugins/localLLM/
│   ├── LocalLLM.qml        REAL entry Scope + FloatingWindow app window; full GUI; agent loop
│   ├── ContextReader.qml   real read-only file/folder reading + stat + run
│   ├── DefaultTheme.qml    standalone palette fallback
│   ├── qmldir              module localLLM (LocalLLM + ContextReader)
│   ├── js/
│   │   ├── Backend.js      REAL: HTTP, NDJSON+SSE streaming, pull, load/unload,
│   │   │                   chatOnce, read-only TOOLS, scope/sensitive checks
│   │   └── ModelCatalog.js curated suggestions, quants, REAL hardware fit
│   └── helper/
│       ├── detect-hardware.sh  real CPU/RAM/GPU/VRAM/disk scan (read-only)
│       └── read-context.sh     real read-only file/folder → context (bounded)
├── registration/          Plugins.js.entry · PluginInfo.js.card ·
│                          settings.json.patch · plugin.json (needsRoot!)
└── tools/check-load.sh    reproducible sandbox load-check (doesn't touch shell)
```

**App window, not a layer.** Like `aequalynfm`, this opens a **real app
window** (`Quickshell.FloatingWindow`), **not** a layer-shell overlay/backdrop
on top of your apps. `toggle` shows/hides it.

**Keybind.** `Super + Shift + L` is *not* used — on Aequalyn it's
`aequalyn-layout prev`; `Super + A` is select-all. Use **`Super + Shift + A`**.
Aequalyn loads `~/.config/hypr/aequalyn/user.lua` last:
```lua
hl.bind("SUPER + SHIFT + A", hl.dsp.exec_cmd("qs ipc call localLLM toggle"), { description = "Local LLM" })
```
then `hyprctl reload`.

**Bar icon.** A bar widget (`widgets/LocalLLMButton.qml`, nf-md-robot) toggles
it; register `localllm: "LocalLLMButton.qml"` in
`plugins/bar/widgets/Widgets.js` `files`, `localllm: "localLLM"` in `plugins`,
add `"localllm"` to `appearance.barRight` + `pluginOrder`, label `localllm:
"Local LLM"`, plugin `localLLM`. Highlighted while the window is open; hidden
when the plugin is off. `qs ipc call localLLM toggle`.

**Copy.** Every chat bubble has a copy button; the thinking strip, the
OpenCode **question card** (question + your answers) and the whole chat
("Copy chat") can be copied with one click through `KitHost.copy` / `wl-copy`.

**IPC.** `qs ipc call localLLM toggle` (`IpcHandler target:"localLLM"`);
only `toggle` is an IPC function (`show()`/`toggle()` on the object aren't IPC).
`Super + Shift + A`, or the bar button, or `qs ipc call localLLM toggle`.
Persistence `~/.local/state/aequalyn/localLLM/` (settings `settings.json` + **chat history `chats.json`**).

---


## 7. Edit files (in granted folders) + OS / desktop actions

**Editing is real.** Separate `editMode`: **`off` (read-only)** · **`ask`
(DEFAULT — shows a diff and asks before every change)** · `allow` (inside
granted folders). Tools: `edit_file` (exact `old_string` -> `new_string`, must
match once), `write_file` (full contents), `create_directory`. **Only paths
inside a granted workspace item**; **sensitive paths and `.git` refused**;
TOCTOU re-check at apply time; **every existing file is backed up to
`<file>.localLLM-bak`**; edit log in the UI. **Verified live:** model rewrote
`notes.txt` via `edit_file` and the backup appeared.

**OS / desktop tools** (separate `actionMode`: **`off` / `ask` DEFAULT /
`allow`**). Read-only: `system_report`, `cpu_usage`, `memory_usage`,
`disk_usage`, `list_applications`, `list_webapps`, `list_plugins`,
`list_wallpapers`, `list_themes`, **`list_windows`** (verify a launch). Actions (confirmation + validation):
`open_website` (**http(s) only**; `file:`/`javascript:` refused),
`open_webapp` (`aequalyn-webapp launch`), `open_application` (**validated
against installed `.desktop` entries**, then `gtk-launch`/`gio launch`),
`set_plugin` (`aequalyn-settings set .plugins`, id validated against
`Plugins.js`; shell live-reloads), `set_wallpaper` (must be an existing image),
`set_theme` (id validated against `aequalyn-themes list --json`).
**GUI launches use `Quickshell.execDetached`**, never a short-lived `Process`
child (that was why "opened windows" didn't actually appear — the child was
torn down). Tool results say "requested launch" rather than falsely claiming
success, and `list_windows` lets the agent verify. **Nothing runs as root.**
Verified live: `memory_usage` → real `free -h`; `open_application("foot")`
twice → **two real foot windows** in `hyprctl clients`.

**UI — Aequalyn design, not a bespoke skin.** The window uses the **control
centre pattern**: title bar with the `ae-mark.svg` brand, a **96px icon rail**,
a page list, and pages built from the **real Settings controls**
(`settings/center/Cc*.qml`: `CcSection`, `CcRow`, `CcToggle`, `CcChoice`,
`CcButton`, `CcField`, `CcNote`, `CcCard`) with the same `Cc.theme` palette,
mono labels, quiet groups, hairlines and 6px radii. Pages: Chat, Sessions,
Backend, Hardware, Model, Download, Workspace, Editing, Actions, About.
Still a **real `FloatingWindow` app window** (like aequalynfm), never a
layer/overlay.


## Install on another Aequalyn machine

```sh
git clone https://github.com/nightdevil00/aequalyn-offline-agent.git && cd aequalyn-offline-agent
./install.sh                       # ~/.config/quickshell, symlink to this checkout
# options: --copy, --shell-root PATH, --state PATH, --hypr-dir PATH,
#          --skill-dir PATH, --pkg-manager apt|pacman|paru|..., --key "SUPER + SHIFT + A",
#          --no-bar, --no-keybind, --no-skill, --no-restart, --uninstall
```

The installer is idempotent, backs up every file it edits to
`~/.local/share/localLLM-install/backups/<timestamp>`, marks its registrations
with `>>> localLLM` comments so `--uninstall` removes exactly its own edits
(including older unmarked ones), validates JS/QML-adjacent files with
`node --check` and `settings.json` with `json.tool`, then restarts the shell.
It never uses sudo/root by itself.

## Install in Aequalyn (real)

1. `cp -r plugins/localLLM ~/.config/quickshell/plugins/localLLM`
   (or `/usr/share/aequalyn/shell/plugins/localLLM`, or a Store repo + `plugin.json`).
2. `Plugins.js` += `registration/Plugins.js.entry` (**includes `needsRoot`** —
   adjust pacman→your package manager; start/stop-ollama systemd).
3. `PluginInfo.js` += `registration/PluginInfo.js.card`.
4. Enable `localLLM` in `AequalynSettings.enabledPlugins` + shipped
   `config/aequalyn/settings.json`; `newPlugins` for existing users.
5. `aequalyn-shell-restart` (or `aequalyn-watchdog restart shell`);
   `qs ipc call localLLM toggle`.

**Root**: only the four pinned `needsRoot` actions; `aequalyn-watchdog
exec-root <id>`. No `pkexec`/`sudo`. No network beyond `127.0.0.1` + your
explicit model downloads; no writes except your model dir + plugin state.

## Verify

```sh
sh tools/check-load.sh                         # -> "Configuration Loaded"
# real end-to-end needs Ollama (or llama.cpp) + a model; see above
```

---



## 8. Web, news, git (new tools)

All read-only unless noted; the LLM stays local, these tools fetch public data
on request and feed the text to the **local** model.

- **`web_search(query)`** — Bing RSS search → title, URL, snippet
  (DDG lite is captcha-blocked from here; search quality varies).
- **`read_website(url)`** — fetches an http(s) page and strips scripts/ads to
  readable text; also reads RSS/Atom feeds. http(s) only, 15s timeout, byte cap.
- **`local_news(region?)`** — **local news based on your location**, detected
  **locally** from `/etc/localtime` (Europe/Bucharest → **RO**) and locale;
  curated RSS per country (RO: HotNews + Digi24; US: NPR/AP; GB: BBC; DE: DW;
  …), world feeds as fallback. Add your own sources in
  `~/.config/aequalyn/localLLM/news-feeds.json`:
  `[{"name":"My feed","url":"https://…/rss"}]`. The **region** field in
  Actions overrides auto-detection. Ask the agent to *summarize* it.
- **`news_sources()`**, **`git_status(path)`**.
- **`git_clone(url, dest?)`** — action (ask by default); **https URLs only**,
  rejects shell metacharacters, destination must be inside your home or a
  granted folder, **never overwrites** an existing path; defaults to
  `~/Projects/<repo>`. Verified cloning a public repo.

Context sizing: 22 tool schemas + news results overflowed Ollama's default
`num_ctx` (**HTTP 400 "prompt longer than context"**). Fixed by sending
`num_ctx` (default **8192**, editable in the Model page) with every chat call,
capping tool results to 6000 chars with a truncation marker, and limiting
`local_news` to 4 items per feed.

Implementation: `helper/web.py` (Python stdlib only: urllib + HTMLParser +
ElementTree; no extra packages). Verified through the QML agent: local RO
headlines, search results, page text and a real clone all returned correctly.

**Honesty:** "offline" refers to the **model**, not these opt-in tools. Each
fetch is visible in the thinking strip + tool trace; nothing is sent to a
remote model.


## 9. OpenCode as a third backend

Pick **OpenCode** in Setup → Backend to use **the models you already have in
OpenCode** (its 83 configured models across providers: opencode / opencode-go,
Gemini, Claude, GPT, Qwen, …). Local inference stays available too.

- **Service**: discovered with `opencode service status`; health via
  `opencode api get /api/info` (the CLI handles discovery + auth — the raw
  HTTP port returns 401 Basic, so the plugin deliberately uses the CLI).
- **Models**: `opencode api get /api/model` → `providerID/modelID`, shown with
  provider + context size. No download needed.
- **Chat**: creates one OpenCode **session per chat** (`POST /api/session`
  with the selected model ref), sends `POST /api/session/{id}/prompt`, and
  polls `GET /api/session/{id}/message` every second. OpenCode returns those
  arrays **newest-first**, so the plugin records the last message id *before*
  each prompt and only reads turn messages newer than that baseline — an old
  assistant greeting can never be replayed. Assistant `text`, `reasoning` and
  `tool` parts fill the chat / thinking strip; a fresh `idle` ends the turn.
  OpenCode's **questions and permission requests** are polled too
  (`GET /api/session/{id}/form|permission`) and shown as a real **QUESTION
  card** with its options/inputs and Allow/Reject buttons — answered through
  `.../form/{id}/reply` (`{"answer":{key:value}}`) or
  `.../permission/{id}/reply` (`{"decision":"once|always|reject"}`). **All
  fields of a multi-question form** are collected (options, text, booleans)
  and submitted **once** with `Submit answers` — no more empty fields. Ask/answer
  events appear in the thinking strip. **Stop** calls `.../interrupt`.
  Fit/quant/num_ctx/Thinking controls are
  hidden for OpenCode (they don't apply to OpenCode models).
- Session ids are stored with each chat, so switching sessions across shell
  restarts keeps the OpenCode conversation.
- **No install, no model download, no service control needed.** OpenCode
  already has its models and manages its own background service; the plugin
  only discovers it through `opencode api` and lists what is already configured.
- Your existing OpenCode config, agents, providers and permissions are used;
  this GUI is just a window onto them.

## UI — the Aequalyn control-centre design

The window is built like **Settings**: title bar with the `ae-mark.svg` brand
and a status pill, a **96px icon rail** (selected tile in `bgSelected` with an
accent edge), a **page list**, and pages made from the **real Settings
controls** in `settings/center/` — `CcSection`, `CcRow`, `CcToggle`,
`CcChoice`, `CcButton`, `CcField`, `CcNote`, `CcCard` — reading the same
`Cc.theme` palette (bg/text/accent, mono labels, quiet boxes, 1px hairlines,
6px radii). Pages: **Chat, Sessions, Backend, Hardware, Model, Download,
Workspace, Editing, Actions, About**. The Chat page has a collapsible
**"AGENT THINKING" strip between the message list and the composer**: it shows
the agent's reasoning as it arrives, each tool call with a short result, and
each agent step — with a live dot while working. Still a **real app window**
(`Quickshell.FloatingWindow`, like aequalynfm), never a layer over your apps;
the bar robot icon / `Super + Shift + A` / `qs ipc call localLLM toggle` still
show and hide it.

## Real-backend facts (used; verified where noted)

**Ollama** `127.0.0.1:11434`, no auth: `GET /api/version`; `GET /api/tags`;
`POST /api/pull {name}` NDJSON; `POST /api/chat {model,messages,stream,think,
tools,options}`; `message.content`+`message.thinking`; `message.tool_calls`;
`role:"tool"`; `GET /api/ps`; `POST /api/generate {keep_alive}`; `keep_alive`;
`num_predict`; `num_ctx`. `ollama pull/run/list/ps/stop/serve`. `systemctl
(start|stop|enable) ollama`. (verified live)
**llama.cpp** `llama-server`, `127.0.0.1:8080`: `GET /health`,`GET /v1/models`,
`POST /v1/chat/completions` (OpenAI, SSE, `tool_calls`, `role:"tool"`,
`reasoning_content`),`POST /completion`; `-m`,`-ngl`,`-c`,`--host`,`--port`,
`--alias`,`--jinja`; GGUF; build `cmake -B build -DGGML_CUDA=ON`. (verified live)
**Hardware**: `nproc`,`/proc/cpuinfo`,`/proc/meminfo`,`nvidia-smi
--query-gpu=name,memory.total,memory.free --format=csv,noheader,nounits`,
`rocm-smi`,`lspci`,`df`,`uname`. **Models**: Ollama library + HF GGUF
(`*-GGUF`, e.g. Qwen/bartowski/unsloth). Sizes/VRAM = estimates.

## Known environment notes
- Fit/size numbers are estimates; real values from hardware + backend + quant.
- System `llama-server` GPU offload can vary by build/GPU; plugin **falls back
  to `-ngl 0`**. Ollama manages its own offload.
- Sensitive-path denylist is best-effort + sandbox; don't point it at secrets.

## License

MIT — see [LICENSE](LICENSE).
- Install package-manager argv is pacman (Aequalyn/Arch); adjust for your distro.
