#!/usr/bin/env bash
# Validate the copied home tree and reconcile the small Arch-specific pieces.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

INSTALL_MODE="${RICE_INSTALL_MODE:-auto}"
REPORT_FILE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)
            INSTALL_MODE="${2:?Missing value for --mode}"
            shift 2
            ;;
        --help | -h)
            printf 'Usage: %s [--mode auto|desktop|wsl]\n' "$(basename -- "$0")"
            exit 0
            ;;
        *) fail "Unknown argument: $1" ;;
    esac
done

case "$INSTALL_MODE" in
    auto) is_wsl && INSTALL_MODE="wsl" || INSTALL_MODE="desktop" ;;
    normal | dual-boot) INSTALL_MODE="desktop" ;;
    desktop | wsl) ;;
    *) fail "Unsupported restore mode: $INSTALL_MODE" ;;
esac

report_path() {
    local label="$1" path="$2" required="${3:-no}" state="missing"

    if [[ -L "$path" ]]; then state="symlink"
    elif [[ -d "$path" ]]; then state="directory"
    elif [[ -f "$path" ]]; then state="file"
    fi
    printf '%s\t%s\t%s\t%s\n' "$label" "$path" "$required" "$state" >>"$REPORT_FILE"
    if [[ "$required" == "yes" && "$state" == "missing" ]]; then
        fail "Required copied home path is missing: $path"
    fi
}

ensure_legacy_theme_link() {
    local canonical="$TARGET_HOME/.local/share/themes"
    local legacy="$TARGET_HOME/.themes"

    [[ -d "$canonical" ]] || fail "Copied theme directory is missing: $canonical"
    if [[ ! -e "$legacy" && ! -L "$legacy" ]]; then
        ln -s -- ".local/share/themes" "$legacy"
        log "Created compatibility theme link: $legacy"
    elif [[ ! -L "$legacy" ]]; then
        warn "$legacy is a real directory; it was preserved."
    fi
}

install_ptyxis_palette() {
    local palette_source="$REPO_ROOT/configs/ptyxis/IB-Glass.palette"
    local palette_target="$TARGET_HOME/.local/share/org.gnome.Ptyxis/palettes/IB-Glass.palette"
    local terminal_source="$REPO_ROOT/configs/ptyxis/gnome-xdg-terminals.list"
    local terminal_target="$TARGET_HOME/.config/gnome-xdg-terminals.list"

    backup_path "$palette_target"
    copy_file "$palette_source" "$palette_target" 0644
    backup_path "$terminal_target"
    copy_file "$terminal_source" "$terminal_target" 0644
}

write_restore_report() {
    local report_dir="$STATE_DIR/reports"

    mkdir -p -- "$report_dir"
    REPORT_FILE="$report_dir/restored-config-$RUN_ID.tsv"
    printf 'asset\tpath\trequired\tstate\n' >"$REPORT_FILE"
    report_path bashrc "$TARGET_HOME/.bashrc" yes
    report_path local-bin "$TARGET_HOME/.local/bin" yes
    report_path fastfetch "$TARGET_HOME/.config/fastfetch" yes
    if [[ "$INSTALL_MODE" == "desktop" ]]; then
        report_path themes "$TARGET_HOME/.local/share/themes" yes
        report_path gtk3 "$TARGET_HOME/.config/gtk-3.0" yes
        report_path gtk4 "$TARGET_HOME/.config/gtk-4.0" yes
        report_path autostart "$TARGET_HOME/.config/autostart" yes
        report_path nautilus-python "$TARGET_HOME/.local/share/nautilus-python/extensions" yes
        report_path ptyxis-palette "$TARGET_HOME/.local/share/org.gnome.Ptyxis/palettes/IB-Glass.palette" yes
        report_path default-terminal "$TARGET_HOME/.config/gnome-xdg-terminals.list" yes
        report_path account-face "$TARGET_HOME/.face" yes
    fi
    log "Configuration restore report: $REPORT_FILE"
}

main() {
    reexec_as_target_user_if_root "$0" "$@"
    require_regular_user
    require_arch
    assert_repo_path "home-dir"

    if [[ "$INSTALL_MODE" == "desktop" ]]; then
        ensure_legacy_theme_link
        install_ptyxis_palette
    fi
    write_restore_report
    log "Configuration reconciliation complete ($INSTALL_MODE mode)."
}

if [[ "${RICE_SOURCE_ONLY:-0}" != "1" ]]; then
    main "$@"
fi
