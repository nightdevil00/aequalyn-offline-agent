#!/bin/sh
# Load-check the localLLM mockup against your installed Aequalyn shell.
# Builds a sandbox shell root in /tmp that symlinks your real shell and adds
# this plugin, then runs quickshell's config check. No changes to your shell.
set -e

SHELL_ROOT="${AEQUALYN_SHELL_ROOT:-$HOME/.config/quickshell}"
[ -f "$SHELL_ROOT/shell.qml" ] || SHELL_ROOT=/usr/share/aequalyn/shell

REPO="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${TMPDIR:-/tmp}/localLLM-check"
rm -rf "$DEST"; mkdir -p "$DEST/plugins"

# symlink everything from the real shell except shell.qml and plugins/ ...
for f in "$SHELL_ROOT"/*; do
    b=$(basename "$f")
    [ "$b" = shell.qml ] && continue
    [ "$b" = plugins ] && continue
    ln -sfn "$f" "$DEST/$b"
done
# ... then re-populate plugins/ from the real shell plus our mockup
for f in "$SHELL_ROOT"/plugins/*; do
    ln -sfn "$f" "$DEST/plugins/$(basename "$f")"
done
ln -sfn "$REPO/plugins/localLLM" "$DEST/plugins/localLLM"

cat > "$DEST/shell.qml" <<'EOF'
//@ pragma UseQApplication
import Quickshell
import QtQuick
import "root:/settings"
import "theme-switcher"
import "plugins/localLLM"

Scope {
  ThemeSwitcher { id: ts }
  LocalLLM { id: llm; theme: ts.theme }
}
EOF

QS=${QS:-quickshell}
timeout 8 "$QS" -p "$DEST/shell.qml" 2>&1 | grep -Ev "Qt 6\.|invalid characters|host portal" || true
