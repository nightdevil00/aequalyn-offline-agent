#!/usr/bin/env bash
# install.sh -- install / uninstall the Aequalyn "localLLM" plugin on any
# Aequalyn system. Idempotent, backs up every file it edits, marks its edits
# so uninstall is clean, and never uses sudo/root by itself.
#
#   ./install.sh                       # install into ~/.config/quickshell
#   ./install.sh --shell-root /path    # other shell tree (system/user)
#   ./install.sh --copy                # copy instead of symlinking the plugin
#   ./install.sh --pkg-manager apt     # fix the pinned needsRoot install commands
#   ./install.sh --key "SUPER + SHIFT + A"
#   ./install.sh --uninstall
#   ./install.sh --no-restart --no-keybind --no-bar --no-skill
#   ./install.sh --state /tmp/settings.json --hypr-dir /tmp/hypr --skill-dir /tmp/skills
#
# Put this repo on git; on another machine: git clone ... && cd <repo> && ./install.sh
set -eu

SRC="$(cd "$(dirname "$0")" && pwd)"
PLUGIN="localLLM"
BAR_ID="localllm"

SHELL_ROOT=""
STATE="$HOME/.config/aequalyn/settings.json"
HYPR_DIR="$HOME/.config/hypr"
SKILL_DIR="$HOME/.agents/skills/local-llm-plugin"
PKG="pacman"
KEY="SUPER + SHIFT + A"
MODE="install"
COPY=0
RESTART=1
BAR=1
KEYBIND=1
SKILL=1

usage() { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

while [ $# -gt 0 ]; do
  case "$1" in
    --shell-root) SHELL_ROOT="$2"; shift 2 ;;
    --state) STATE="$2"; shift 2 ;;
    --hypr-dir) HYPR_DIR="$2"; shift 2 ;;
    --skill-dir) SKILL_DIR="$2"; shift 2 ;;
    --pkg-manager) PKG="$2"; shift 2 ;;
    --key) KEY="$2"; shift 2 ;;
    --uninstall) MODE=uninstall; shift ;;
    --copy) COPY=1; shift ;;
    --no-restart) RESTART=0; shift ;;
    --no-bar) BAR=0; shift ;;
    --no-keybind) KEYBIND=0; shift ;;
    --no-skill) SKILL=0; shift ;;
    -h|--help) usage ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

# ---------------------------------------------------------------- basics ----
[ -f "$SRC/plugins/$PLUGIN/LocalLLM.qml" ] || { echo "missing plugin source at $SRC/plugins/$PLUGIN" >&2; exit 1; }
[ -f "$SRC/registration/Plugins.js.entry" ] || { echo "missing registration/ files" >&2; exit 1; }

if [ -z "$SHELL_ROOT" ]; then
  if [ -f "$HOME/.config/quickshell/Plugins.js" ]; then SHELL_ROOT="$HOME/.config/quickshell"
  elif [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/Plugins.js" ]; then SHELL_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell"
  elif [ -f /usr/share/aequalyn/shell/Plugins.js ] && [ -w /usr/share/aequalyn/shell ]; then SHELL_ROOT=/usr/share/aequalyn/shell
  else echo "no writable Aequalyn shell tree found; pass --shell-root PATH" >&2; exit 1; fi
fi
for f in Plugins.js PluginInfo.js settings/AequalynSettings.qml plugins/bar/widgets/Widgets.js; do
  [ -f "$SHELL_ROOT/$f" ] || { echo "not an Aequalyn shell tree: $SHELL_ROOT/$f missing" >&2; exit 1; }
done

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$HOME/.local/share/localLLM-install/backups/$STAMP"
mkdir -p "$BACKUP/plugins/bar/widgets"
backup() { [ -e "$1" ] && cp -a "$1" "$BACKUP/${2:-$(basename "$1")}" 2>/dev/null || true; }

TARGET="$SHELL_ROOT/plugins/$PLUGIN"
WIDGET="$SHELL_ROOT/plugins/bar/widgets/LocalLLMButton.qml"
HYPR_USER="$HYPR_DIR/aequalyn/user.lua"

# ------------------------------------------------------------ plugin dir ----
if [ "$MODE" = install ]; then
  backup "$TARGET"
  if [ -L "$TARGET" ] || [ -f "$TARGET" ]; then rm -rf "$TARGET"; fi
  mkdir -p "$(dirname "$TARGET")"
  if [ "$COPY" -eq 1 ]; then cp -a "$SRC/plugins/$PLUGIN" "$TARGET"
  else ln -s "$SRC/plugins/$PLUGIN" "$TARGET"; fi
  echo "plugin: $TARGET $([ "$COPY" -eq 1 ] && echo '(copy)' || echo "-> $SRC/plugins/$PLUGIN")"
  if [ "$BAR" -eq 1 ]; then
    backup "$WIDGET" LocalLLMButton.qml
    mkdir -p "$(dirname "$WIDGET")"
    cp "$SRC/plugins/localLLM/widgets/LocalLLMButton.qml" "$WIDGET"
    echo "bar widget: $WIDGET"
  fi
  if [ "$SKILL" -eq 1 ]; then
    mkdir -p "$SKILL_DIR"; cp "$SRC/SKILL.md" "$SKILL_DIR/SKILL.md"
    echo "skill: $SKILL_DIR/SKILL.md"
  fi
else
  if [ -L "$TARGET" ] || [ -d "$TARGET" ]; then
    if [ -L "$TARGET" ] && [ "$(readlink "$TARGET")" = "$SRC/plugins/$PLUGIN" ]; then rm "$TARGET"
    elif [ "$COPY" -eq 1 ] || [ -d "$TARGET" ]; then rm -rf "$TARGET"
    fi
    echo "removed plugin: $TARGET"
  fi
  if [ "$BAR" -eq 1 ] && [ -f "$WIDGET" ]; then rm -f "$WIDGET"; echo "removed bar widget"; fi
  if [ "$SKILL" -eq 1 ] && [ -f "$SKILL_DIR/SKILL.md" ]; then rm -f "$SKILL_DIR/SKILL.md"; rmdir "$SKILL_DIR" 2>/dev/null || true; echo "removed skill"; fi
fi

# ------------------------------------------------------------ text edits ----
# All registration edits are idempotent and bracketed by marker comments.
backup "$SHELL_ROOT/Plugins.js" Plugins.js
backup "$SHELL_ROOT/PluginInfo.js" PluginInfo.js
backup "$SHELL_ROOT/settings/AequalynSettings.qml" AequalynSettings.qml
backup "$SHELL_ROOT/plugins/bar/widgets/Widgets.js" Widgets.js
backup "$STATE" settings.json
backup "$HYPR_USER" user.lua

python3 - "$MODE" "$SRC" "$SHELL_ROOT" "$STATE" "$HYPR_USER" "$PKG" "$KEY" "$BAR" "$KEYBIND" <<'PY'
import json, os, re, sys
mode, src, shell, state, hypr, pkg, key, bar, keybind = sys.argv[1:10]
bar = bar == "1"; keybind = keybind == "1"
START, END = "// >>> localLLM", "// <<< localLLM"

def read(p):
    with open(p, encoding="utf-8") as f: return f.read()
def write(p, s):
    with open(p, "w", encoding="utf-8") as f: f.write(s)

def strip_marks(s):
    out, skip = [], False
    for line in s.splitlines(True):
        t = line.strip()
        if t.lstrip("/#-").strip() == ">>> localLLM": skip = True; continue
        if t.lstrip("/#-").strip() == "<<< localLLM": skip = False; continue
        if not skip: out.append(line)
    return "".join(out)

def marked(block, style="//"):
    return "\n%s >>> localLLM\n%s\n%s <<< localLLM\n" % (style, block.rstrip(), style)

def remove_object_with(s, token):
    """Remove the JS object literal containing `token` (unmarked leftovers)."""
    while True:
        i = s.find(token)
        if i < 0: return s
        depth = 0; start = None
        for k in range(i, -1, -1):
            if s[k] == "}": depth += 1
            elif s[k] == "{":
                if depth == 0: start = k; break
                depth -= 1
        if start is None: return s
        depth = 0; end = None
        for k in range(start, len(s)):
            if s[k] == "{": depth += 1
            elif s[k] == "}":
                depth -= 1
                if depth == 0: end = k; break
        if end is None: return s
        j = end + 1
        while j < len(s) and s[j] in " \t": j += 1
        if j < len(s) and s[j] == ",": j += 1
        ls = s.rfind("\n", 0, start) + 1
        s = s[:ls] + s[j:]

def remove_object_after(s, token):
    """Remove the object literal that is the VALUE of `token:` (e.g. a map entry)."""
    while True:
        i = s.find(token)
        if i < 0: return s
        b = s.find("{", i)
        if b < 0: return s
        depth = 0; end = None
        for k in range(b, len(s)):
            if s[k] == "{": depth += 1
            elif s[k] == "}":
                depth -= 1
                if depth == 0: end = k; break
        if end is None: return s
        j = end + 1
        while j < len(s) and s[j] in " \t": j += 1
        if j < len(s) and s[j] == ",": j += 1
        ls = s.rfind("\n", 0, i) + 1
        s = s[:ls] + s[j:]

def insert_before_last(s, needle, block):
    if START in s: s = strip_marks(s)
    i = s.rfind(needle)
    if i < 0: raise SystemExit("cannot find %r in this file" % needle)
    return s[:i].rstrip() + "\n" + marked(block) + s[i:]

def insert_after(s, needle, block):
    if START in s: s = strip_marks(s)
    i = s.find(needle)
    if i < 0: raise SystemExit("cannot find %r in this file" % needle)
    i += len(needle)
    return s[:i] + "\n" + marked(block).lstrip("\n") + s[i:]

# package-manager specific pinned needsRoot commands
cmds = {
    "pacman": ("/usr/bin/pacman", "-S", "--noconfirm"),
    "paru": ("/usr/bin/paru", "-S", "--noconfirm"),
    "yay": ("/usr/bin/yay", "-S", "--noconfirm"),
    "apt": ("/usr/bin/apt-get", "install", "-y"),
    "dnf": ("/usr/bin/dnf", "install", "-y"),
    "zypper": ("/usr/bin/zypper", "in", "-y"),
}
base = cmds.get(pkg, cmds["pacman"])
def cmd(name): return json.dumps([base[0], base[1], base[2], name])

plugins_entry = '''    { id: "localLLM", label: "Local LLM", source: "plugins/localLLM/LocalLLM.qml",
      needsRoot: [
        { "id": "install-ollama", "label": "Install Ollama", "about": "Offline local LLM engine",
          "command": %s },
        { "id": "install-llamacpp", "label": "Install llama.cpp", "about": "Offline local LLM engine",
          "command": %s },
        { "id": "start-ollama", "label": "Start Ollama service", "about": "systemctl start ollama",
          "command": ["/usr/bin/systemctl", "start", "ollama"] },
        { "id": "stop-ollama", "label": "Stop Ollama service", "about": "systemctl stop ollama",
          "command": ["/usr/bin/systemctl", "stop", "ollama"] }
      ] },''' % (cmd("ollama"), cmd("llama.cpp"))

info_card = '''    localLLM: { icon: "\\u{F06A9}", group: "key", keys: "%s", page: "",
                about: "Local LLM chat (Ollama / llama.cpp / OpenCode) with read-only file access." },''' % key

widgets_files = '    localllm: "LocalLLMButton.qml",'
widgets_plugins = '    localllm: "localLLM",'
widget_label = '    localllm: "Local LLM",'

def edit_plugins():
    p = os.path.join(shell, "Plugins.js"); s = strip_marks(read(p))
    if mode == "install":
        s = remove_object_with(s, 'id: "localLLM"')
        s = insert_before_last(s, "];", plugins_entry)
    else: s = strip_marks(s)
    write(p, s)

def edit_info():
    p = os.path.join(shell, "PluginInfo.js"); s = strip_marks(read(p))
    if mode == "install":
        s = remove_object_after(s, "localLLM:")
        s = insert_after(s, "= {", info_card)
    else: s = strip_marks(s)
    write(p, s)

def edit_widgets():
    if not bar: return
    p = os.path.join(shell, "plugins/bar/widgets/Widgets.js"); s = strip_marks(read(p))
    if mode == "install":
        s = re.sub(r'^\s*localllm:.*\n', '', s, flags=re.M)
        s = insert_after(s, "var files = {", widgets_files)
        s = insert_after(s, "var plugins = {", widgets_plugins)
    else:
        s = strip_marks(s)
        s = re.sub(r',\s*localllm:\s*"[^"]*"', "", s)
        s = re.sub(r'localllm:\s*"[^"]*",?\s*', "", s)
    write(p, s)

def array_add(s, declaration, value):
    i = s.find(declaration)
    if i < 0: return s
    j = s.find("[", i); depth = 0; end = None
    for k in range(j, len(s)):
        if s[k] == "[": depth += 1
        elif s[k] == "]":
            depth -= 1
            if depth == 0: end = k; break
    if end is None: return s
    chunk = s[j:end]
    if '"%s"' % value in chunk: return s
    return s[:end].rstrip() + ', "%s" ' % value + s[end:]

def array_remove(s, declaration, value):
    i = s.find(declaration)
    if i < 0: return s
    j = s.find("[", i); depth = 0; end = None
    for k in range(j, len(s)):
        if s[k] == "[": depth += 1
        elif s[k] == "]":
            depth -= 1
            if depth == 0: end = k; break
    if end is None: return s
    chunk = s[j:end]
    chunk = re.sub(r'\s*,\s*"%s"' % re.escape(value), "", chunk)
    chunk = re.sub(r'"%s"\s*,\s*' % re.escape(value), "", chunk)
    return s[:j] + chunk + s[end:]

def edit_settings_qml():
    p = os.path.join(shell, "settings/AequalynSettings.qml"); s = read(p)
    for decl in ["property var enabledPlugins:", "readonly property var newPlugins:",
                 "property var barRight:"]:
        s = array_add(s, decl, "localLLM" if "barRight" not in decl else "localllm") if mode == "install" \
            else array_remove(s, decl, "localLLM" if "barRight" not in decl else "localllm")
    if mode == "install":
        if "localllm:" not in s:
            needle = "title: \"Window title\""
            if needle in s: s = insert_after(s, needle, widget_label)
    else:
        s = strip_marks(s)
        s = re.sub(r'^\s*localllm:\s*"[^"]*",?\s*\n', '', s, flags=re.M)
        s = re.sub(r',\s*"(?:localLLM|localllm)"', "", s)
        s = re.sub(r'"(?:localLLM|localllm)"\s*,', "", s)
    write(p, s)

def edit_state():
    if not os.path.exists(state): return
    try: d = json.load(open(state, encoding="utf-8"))
    except Exception: return
    pl = d.get("plugins", [])
    if isinstance(pl, list):
        if mode == "install" and "localLLM" not in pl: pl.append("localLLM")
        if mode == "uninstall": pl = [x for x in pl if x != "localLLM"]
        d["plugins"] = pl
    ap = d.setdefault("appearance", {})
    for k in ("barRight", "pluginOrder"):
        arr = ap.get(k, [])
        if isinstance(arr, list):
            if mode == "install" and "localllm" not in arr: arr.append("localllm")
            if mode == "uninstall": arr = [x for x in arr if x != "localllm"]
            ap[k] = arr
    with open(state, "w", encoding="utf-8") as f: json.dump(d, f, indent=2); f.write("\n")

def edit_hypr():
    if not keybind: return
    os.makedirs(os.path.dirname(hypr), exist_ok=True)
    s = read(hypr) if os.path.exists(hypr) else "-- user overrides (loaded last)\n"
    line = 'hl.bind("%s", hl.dsp.exec_cmd("qs ipc call localLLM toggle"), { description = "Local LLM" })' % key
    if mode == "install":
        if "localLLM toggle" not in s:
            s = s.rstrip() + "\n\n" + marked("-- localLLM keybind (verify with: hyprctl binds)\n" + line, "--")
    else:
        s = strip_marks(s)
    write(hypr, s)

edit_plugins(); edit_info(); edit_widgets(); edit_settings_qml(); edit_state(); edit_hypr()
print("registration edits: %s" % mode)
PY

# -------------------------------------------------------------- validate ----
for f in Plugins.js PluginInfo.js plugins/bar/widgets/Widgets.js; do
  python3 -c 'import sys;open("/tmp/_llm_js_check","w").write("".join(l for l in open(sys.argv[1]) if not l.startswith(".pragma")))' "$SHELL_ROOT/$f"
  node --check /tmp/_llm_js_check || { echo "JS check failed for $f; backups in $BACKUP" >&2; exit 1; }
done
python3 -m json.tool "$STATE" >/dev/null || { echo "settings.json invalid; backups in $BACKUP" >&2; exit 1; }

# --------------------------------------------------------------- finish ----
if [ "$RESTART" -eq 1 ] && command -v aequalyn-shell-restart >/dev/null 2>&1; then
  aequalyn-shell-restart >/dev/null 2>&1 || aequalyn-watchdog restart shell >/dev/null 2>&1 || true
  echo "shell restarted"
fi

echo
echo "$([ "$MODE" = install ] && echo INSTALLED || echo UNINSTALLED) localLLM"
echo "shell tree: $SHELL_ROOT"
echo "backups:    $BACKUP"
if [ "$MODE" = install ]; then
  echo "verify:     sh '$SRC/tools/check-load.sh'  (expect: Configuration Loaded)"
  echo "toggle:     qs ipc call localLLM toggle   (or $KEY / bar robot icon)"
fi
