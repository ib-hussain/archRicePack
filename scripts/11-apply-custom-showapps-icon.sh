#!/usr/bin/env bash
# Compatibility entry point for the former Show Applications icon stage.
# The icon now belongs to arch-style-dock@ib-hussain, so this installs that
# extension instead of patching deleted Dash-to-Dock source files.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_user_session

readonly EXT_UUID="arch-style-dock@ib-hussain"
readonly SOURCE_DIR="$REPO_ROOT/configs/extensions/$EXT_UUID"
readonly DEST_DIR="$TARGET_HOME/.local/share/gnome-shell/extensions/$EXT_UUID"

[[ -f "$SOURCE_DIR/metadata.json" ]] ||
    fail "Required dock extension source is missing: $SOURCE_DIR"
command -v rsync >/dev/null 2>&1 || install_pacman_package rsync
command -v glib-compile-schemas >/dev/null 2>&1 ||
    fail "glib-compile-schemas is unavailable."

if [[ -e "$DEST_DIR" || -L "$DEST_DIR" ]]; then
    backup_path "$DEST_DIR"
fi
mkdir -p -- "$DEST_DIR"
rsync -a --delete -- "$SOURCE_DIR/" "$DEST_DIR/"
rm -f -- "$DEST_DIR/schemas/gschemas.compiled"
glib-compile-schemas --strict "$DEST_DIR/schemas"

for legacy_uuid in \
    "arch-dock-icon@ib-hussain" \
    "dash-to-dock@micxgx.gmail.com" \
    "rice-dock@ib-hussain"
do
    gnome-extensions disable "$legacy_uuid" >/dev/null 2>&1 || true
done

if gnome-extensions enable "$EXT_UUID" >/dev/null 2>&1; then
    log "Enabled $EXT_UUID."
else
    python3 - "$EXT_UUID" <<'PY'
import ast
import subprocess
import sys

uuid = sys.argv[1]
schema = "org.gnome.shell"

def read(key):
    value = subprocess.check_output(["gsettings", "get", schema, key], text=True).strip()
    if value.startswith("@as "):
        value = value[4:]
    parsed = ast.literal_eval(value)
    return list(parsed) if isinstance(parsed, list) else []

enabled = read("enabled-extensions")
disabled = read("disabled-extensions")
if uuid not in enabled:
    enabled.append(uuid)
disabled = [item for item in disabled if item != uuid]
render = lambda items: "[" + ", ".join(repr(item) for item in items) + "]"
subprocess.run(["gsettings", "set", schema, "enabled-extensions", render(enabled)], check=True)
subprocess.run(["gsettings", "set", schema, "disabled-extensions", render(disabled)], check=True)
PY
    log "Persisted $EXT_UUID for the next GNOME login."
fi

log "MacOS dock extension installation complete."
