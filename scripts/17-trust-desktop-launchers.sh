#!/usr/bin/env bash
# Trust the desktop launchers restored into the current user's GNOME session.
set -Eeuo pipefail
IFS=$'\n\t'
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_gnome_session
require_command gio

desktop_dir="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
desktop_dir="${desktop_dir:-$TARGET_HOME/Desktop}"
[[ -d "$desktop_dir" ]] || fail "Desktop directory does not exist: $desktop_dir"

count=0
failed=0
while IFS= read -r -d '' launcher; do
    if chmod u+x -- "$launcher" && gio set "$launcher" metadata::trusted true; then
        log "Allowed desktop launcher: $launcher"
        count=$((count + 1))
    else
        warn "Could not trust desktop launcher: $launcher"
        failed=$((failed + 1))
    fi
done < <(find "$desktop_dir" -maxdepth 1 -type f -name '*.desktop' -print0)

if [[ -f "$desktop_dir/.bt-connect.sh" ]]; then
    chmod u+x -- "$desktop_dir/.bt-connect.sh"
fi

((failed == 0)) || fail "Could not trust $failed desktop launcher(s). Check the GVFS session and permissions."
log "Allowed $count desktop launcher(s) in $desktop_dir."
