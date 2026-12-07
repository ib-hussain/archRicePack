#!/usr/bin/env bash
# Restore the captured home tree before packages or desktop settings are changed.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

readonly HOME_SOURCE="$REPO_ROOT/home-dir"
readonly CAPTURED_HOME="${RICE_CAPTURED_HOME:-/home/ibrahim}"

target_for_source() {
    local source_path="$1"
    local relative_path="${source_path#"$HOME_SOURCE"/}"
    local target_path="$TARGET_HOME/$relative_path"

    case "$target_path" in
        "$TARGET_HOME"/*) printf '%s\n' "$target_path" ;;
        *) fail "Refusing unsafe home restore destination: $target_path" ;;
    esac
}

prepare_directories() {
    local source_path=""
    local target_path=""

    while IFS= read -r -d '' source_path; do
        target_path="$(target_for_source "$source_path")"
        if [[ -L "$target_path" || (-e "$target_path" && ! -d "$target_path") ]]; then
            rm -rf -- "$target_path"
        fi
        mkdir -p -- "$target_path"
        chmod u+rwx "$target_path"
    done < <(find "$HOME_SOURCE" -mindepth 1 -type d -print0)
}

copy_files_and_links() {
    local source_path=""
    local target_path=""
    local copied=0

    while IFS= read -r -d '' source_path; do
        target_path="$(target_for_source "$source_path")"
        if [[ -e "$target_path" || -L "$target_path" ]]; then
            rm -rf -- "$target_path"
        fi
        cp -a -- "$source_path" "$target_path"
        [[ -L "$target_path" ]] || chmod u+rw "$target_path"
        copied=$((copied + 1))
    done < <(find "$HOME_SOURCE" -mindepth 1 ! -type d -print0)

    printf '%s\n' "$copied"
}

rewrite_captured_home_paths() {
    local source_path=""
    local target_path=""
    local escaped_target="$TARGET_HOME"

    escaped_target="${escaped_target//\\/\\\\}"
    escaped_target="${escaped_target//&/\\&}"
    escaped_target="${escaped_target//|/\\|}"

    while IFS= read -r -d '' source_path; do
        grep -Iq . "$source_path" || continue
        target_path="$(target_for_source "$source_path")"
        [[ -f "$target_path" ]] || continue
        sed -i "s|$CAPTURED_HOME|$escaped_target|g" "$target_path"
    done < <(find "$HOME_SOURCE" -mindepth 1 -type f -print0)
}

restore_home_directory() {
    local copied=""

    [[ -d "$HOME_SOURCE" ]] ||
        fail "Captured home-directory source is missing: $HOME_SOURCE"
    [[ -d "$TARGET_HOME" ]] ||
        fail "Target home directory is missing: $TARGET_HOME"

    prepare_directories
    copied="$(copy_files_and_links)"
    rewrite_captured_home_paths

    if [[ -d "$TARGET_HOME/.local/bin" ]]; then
        find "$TARGET_HOME/.local/bin" -maxdepth 1 -type f -exec chmod u+rx {} +
    fi
    log "Restored $copied captured home-directory entries into $TARGET_HOME."
}

main() {
    reexec_as_target_user_if_root "$0" "$@"
    require_regular_user
    require_arch
    assert_repo_path "home-dir"
    restore_home_directory
}

if [[ "${RICE_SOURCE_ONLY:-0}" != "1" ]]; then
    main "$@"
fi
