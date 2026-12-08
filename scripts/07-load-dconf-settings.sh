#!/usr/bin/env bash
# Load the complete GNOME/application Dconf snapshot captured from the working
# Ubuntu desktop. Extension code and final extension state are handled by stage
# 08 immediately afterwards.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

readonly DCONF_SOURCE="$REPO_ROOT/configs/dconf/dconf-complete.ini"
REPORT_FILE=""

rewrite_home_uris() {
    local destination="$1"

    python3 - "$DCONF_SOURCE" "$TARGET_HOME" "$destination" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1])
target_home = Path(sys.argv[2])
destination = Path(sys.argv[3])

text = source.read_text(encoding="utf-8")
# The snapshot was captured from Ibrahim's account. Dconf stores wallpaper and
# related user files as file URIs, so only that stable source-home prefix is
# made portable; every actual Dconf key/value remains intact.
text = text.replace("file:///home/ibrahim", target_home.as_uri())
destination.write_text(text, encoding="utf-8")
PY
}

backup_current_dconf() {
    local destination="$BACKUP_ROOT/dconf-before-load.ini"

    mkdir -p -- "$BACKUP_ROOT"
    dconf dump / >"$destination"
    log "Backed up current Dconf database: $destination"
}

load_snapshot() {
    local prepared=""

    [[ -f "$DCONF_SOURCE" ]] ||
        fail "Dconf snapshot is missing: $DCONF_SOURCE"

    prepared="$(make_temp_file)"
    register_temp_path "$prepared"
    rewrite_home_uris "$prepared"

    dconf load / <"$prepared"
    log "Loaded complete Dconf snapshot: $DCONF_SOURCE"
}

write_report() {
    local report_dir="$STATE_DIR/reports"

    mkdir -p -- "$report_dir"
    REPORT_FILE="$report_dir/dconf-$RUN_ID.tsv"
    {
        printf 'item\tvalue\n'
        printf 'source\t%s\n' "$DCONF_SOURCE"
        printf 'backup\t%s\n' "$BACKUP_ROOT/dconf-before-load.ini"
        printf 'target-home\t%s\n' "$TARGET_HOME"
        printf 'status\tloaded\n'
    } >"$REPORT_FILE"
    log "Dconf load report: $REPORT_FILE"
}

main() {
    require_gnome_session
    require_arch
    require_command dconf
    assert_repo_path "configs/dconf/dconf-complete.ini"

    backup_current_dconf
    load_snapshot
    write_report

    log "Dconf settings load stage complete."
}

if [[ "${RICE_SOURCE_ONLY:-0}" != "1" ]]; then
    main "$@"
fi
