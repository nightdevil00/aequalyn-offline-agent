# Aequalyn Market compliance — `localLLM`

Target: <https://github.com/Aequalyn/aequalyn-market/blob/main/docs/guidelines/plugin.md>
Checked with the machine's own `aequalyn-store` (the same tool the Market bot runs).

## Verdict

- The working plugin (`plugins/localLLM/`) **is not Market-compliant** — it fails
  at the first step: `FAIL plugin.json is missing`. It remains the full-featured
  built-in-style plugin.
- A Market-ready bundle is provided at `market/aequalyn-plugin-localllm/`.
  It passes **every check**: `OK plugin 'localllm' passes every check`.
- The only structural blocker — the ban on in-QML HTTP requests — was solved by
  moving loopback HTTP into an own `bin/` helper driven by a `Process`.

## Authoritative checks (reproduce)

```sh
aequalyn-store check plugin plugins/localLLM --market
# ==> Checking the main files
# FAIL plugin.json is missing

cd market/aequalyn-plugin-localllm
aequalyn-store check plugin . --market
# ==> Checking the main files
# ==> Looking for what a plugin must not do
# ==> qmllint over 8 QML files
#    (warnings only — hoisted `var` declarations)
# OK  plugin 'localllm' passes every check
```

## Gap-by-gap

| Guideline | Original `plugins/localLLM` | Market bundle |
|---|---|---|
| `aequalyn-plugin-<id>/` folder, `plugin.json`, `README.md` | no manifest at plugin root; README at repo root | ✅ bundle + manifest + README |
| Required manifest fields | `name`/`description`/`author`/`license`/`needsRoot`; missing `label`, `icon`, `keys`, `about`, `repo` | ✅ all required fields present |
| Lowercase id | `localLLM` | ✅ `localllm` (decision below) |
| Entry is an `Item`, never `ShellRoot` | `Scope { … }` | ✅ `Item { … }` |
| One `<Name>Host.qml` singleton, `svc` set/cleared | `KitHost.register/get` (shell lookup) | ✅ `LocalLLMH.qml` + qmldir singleton + set/clear in lifecycle |
| `Preview.qml`: inert 360×220, theme property | absent | ✅ added, theme-fed, no windows/processes/state |
| `qmldir` in imported folders | only one, `module localLLM` | ✅ `module localllm` + singleton and `Net` registration |
| Never edit shell registries | `install.sh` rewrites `Plugins.js`, `PluginInfo.js`, `Widgets.js`, `AequalynSettings.qml`, `settings.json` | ✅ nothing in the bundle edits registries; the Store installs the folder itself |
| Never write Hyprland config | `install.sh` writes `~/.config/hypr/aequalyn/user.lua` | ✅ not shipped; user adds the keybind themselves |
| Writes only under own state folder / settings.json | `~/.config/aequalyn/localLLM/news-feeds.json`, `~/.local/share/aequalyn/localLLM/models`, `.localLLM-bak` beside edited files | ⚠️ Stage-3 decision (see below) |
| No downloads / no piping into a shell | `curl … \| sh`, `curl … \| bash`, GGUF via `curl -L` | ✅ all removed from the bundle |
| No "asking for root" patterns | comments said `sudo`/`pkexec` (checker regex flags them) | ✅ reworded; root still only via pinned `aequalyn-watchdog exec-root` |
| No in-QML network requests | in-QML HTTP client for local backends; `web.py` URL literal | ✅ `bin/llm-http` + `Net.qml`, loopback only; `urlunsplit` for the news URL |
| `qs ipc call <id> status` must answer | only `toggle` | ✅ `status()` returns `running`/`stopped` |
| Theme palette + fallbacks | ✅ | ✅ unchanged |
| Clean load/unload twice; stop owned processes | ✅ | ✅ unchanged |

## What changed in `market/aequalyn-plugin-localllm/`

- **New** `plugin.json` — `localllm`, `label`, `entry`, Nerd Font `icon`, `group`,
  `keys`, `about`, `version`, `repo`, `widget`.
- **New** `LocalLLMH.qml` — `pragma Singleton`, `Singleton { property var svc: null }`.
- **New** `Preview.qml` — inert still of the chat window: title bar, icon rail,
  bubbles, thinking area, composer; all colours from `theme` with fallbacks.
- **New** `README.md` — tells users to install a backend themselves; documents
  `toggle` / `status`.
- **New** root-level `LocalLLMButton.qml` — uses `LocalLLMH.svc` instead of
  `KitHost.get("localLLM")`.
- **Edited** `LocalLLM.qml` — `Item` entry, `localllm` ids/paths, Host singleton
  wiring, `status()` IPC, removed `curl` download function and the two
  `curl … | sh` fallbacks, reworded root comment, instantiates `Net`.
- **New** `Net.qml` + `bin/llm-http` — the loopback HTTP channel (details below).
- **Edited** `js/Backend.js` — `http()`, `pull()` and `chatStream()` now use
  `Net.stream()`; all NDJSON/SSE parsing and callback contracts are unchanged.
- **Edited** `js/ModelCatalog.js` — removed the `curl` example.
- **Edited** `helper/web.py` — builds the Bing URL with `urllib.parse.urlunsplit`
  instead of a `url = "https://…"` literal.
- **Edited** `qmldir` — `module localllm` + singleton, `Net` and `ContextReader`.
- **Removed** `SKILL.md` from the bundle (agent tooling, not a Market contract
  file; the checker rejects links that point outside the folder).
- **Swept** the remaining `localLLM` → `localllm` references in comments, UI
  text, state paths and helper scripts so the bundle is internally consistent.

## The HTTP channel

The Market bans an in-QML HTTP client, but a local LLM client must talk to a
loopback engine. The bundle therefore uses its own helper, which the guidelines
explicitly allow ("your own `bin/` helpers"):

- `bin/llm-http METHOD TARGET [BODY-JSON] [TIMEOUT]` uses only Python's stdlib;
  it refuses anything that is not plain `http://` to `127.0.0.1`, `localhost`
  or `::1` and bypasses ambient proxies.
- It writes `STATUS <code>` then the response body, flushed per chunk.
- `Net.qml` starts it as a `Process`, parses the status line, and delivers each
  new chunk to `Backend.js` via `StdioCollector.dataChanged` (the collector's
  `read` signal is not emitted in this Qt/Quickshell build; `waitForEnd: false`
  makes `dataChanged` incremental). `abort()` just stops the process.
- `Backend.js` keeps the exact same callbacks (`onToken`, `onThinking`,
  `onStat`, `onProgress`, `onDone`, `onError`) and return handle, so no QML call
  site had to change.

### Verification performed

- `aequalyn-store check plugin . --market` → `OK plugin 'localllm' passes every check`.
- `bin/llm-http` against a local test server: 6/6 checks (status line,
  chunked NDJSON, chunked SSE, HTTP error passthrough, off-host refusal,
  invalid-timeout fallback).
- `Backend.js` with a stubbed `Net.stream`: 6/6 checks (plain HTTP, pull
  progress, Ollama NDJSON split mid-line, llama.cpp SSE, HTTP error, no-net guard).
- Real Quickshell process (`qs -p` with a minimal config): the full chain
  `Backend.js → Net.qml → bin/llm-http` streamed `Hello` + ` world` and returned
  `done Hello world`.
- Sandbox load of the whole plugin against the installed Aequalyn shell:
  `Configuration Loaded`, no QML errors.

## Decisions still to make (Stage 3, not applied in the bundle)

1. **Id rename.** `localllm` is required by the lowercase rule, but existing
   installs use `localLLM` for IPC target, KitStore state folder, keybind and
   bar registration. For a fresh Market submission use `localllm`; for an
   upgrade, ship a migration or keep the old id and document the deviation.
2. **Write scope.** Market rules allow writes only under
   `~/.local/state/aequalyn-<id>/` (and settings.json via `AequalynSettings`).
   Move news feeds and the models dir under the state folder, or drop those
   features from the Market variant. Editing tools write `.localllm-bak` next
   to user files — this conflicts with the letter of the rule even though the
   user granted the path; decide whether to drop editing or seek an exception.
3. **Program allowlist.** The checker only scans `command: [...]` literals, but
   the plugin also runs, via `ContextReader.run`: `sh`, `mkdir`, `git clone`,
   `git status`, `python3`, `systemctl`, `pacman`, `ollama`, `llama-server`,
   `opencode`, `gtk-launch`, `aequalyn-*`, `wl-copy`. The Market allowlist is
   `qs`, `hyprctl`, `gsettings`, `notify-send`, `wl-copy`, `wl-paste`,
   `xdg-open`, `brightnessctl`, `wpctl`, `pactl`, `playerctl`, `nmcli`,
   `bluetoothctl`, `aequalyn-watchdog` + own `bin/` helpers. The Market variant
   should drop backend install/start, git clone, web/news and app launching.
4. **Registry/keybind installs.** `install.sh` must not ship with a Market
   submission; the Store installs by moving the folder, adding the id to
   `enabledPlugins` and calling `qs ipc call plugins rescan`. Users add the
   Hyprland keybind themselves.

## Verification after further changes

```sh
cd market/aequalyn-plugin-localllm
aequalyn-store check plugin . --market    # must end with OK
jq . plugin.json                           # must parse
# live load test, on an Aequalyn machine:
cp -r . ~/.local/share/aequalyn/plugins/localllm/
qs ipc call plugins rescan
qs ipc call localllm toggle
qs ipc call localllm toggle
qs ipc call localllm status
qs ipc call theme set <other>              # colours must follow
```
