#!/usr/bin/env bash
# Install the curated Bash environment and Fastfetch helpers.
#
# pyenv itself comes from the package stage and the requested Python runtime is
# installed once by install-rice.sh through the shared helper in 00-common.sh.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

REPORT_FILE=""

install_shell_configuration() {
    local source_bashrc="$REPO_ROOT/home-dir/.bashrc"

    [[ -f "$source_bashrc" ]] ||
        fail "Curated Bash configuration is missing: $source_bashrc"
    bash -n "$source_bashrc" ||
        fail "Repository Bash configuration failed syntax validation."

    backup_path "$TARGET_HOME/.bashrc"
    backup_path "$TARGET_HOME/.bash_profile"
    backup_path "$TARGET_HOME/.bash_logout"

    # Install complete files. Never append: appending made every rerun duplicate
    # aliases, PATH changes, pyenv initialization, and Fastfetch startup.
    copy_file "$source_bashrc" "$TARGET_HOME/.bashrc" 0644
    copy_file \
        "$REPO_ROOT/home-dir/.bash_profile" \
        "$TARGET_HOME/.bash_profile" \
        0644
    copy_file \
        "$REPO_ROOT/home-dir/.bash_logout" \
        "$TARGET_HOME/.bash_logout" \
        0644

    bash -n "$TARGET_HOME/.bashrc"
    if [[ -f "$TARGET_HOME/.bash_profile" ]]; then
        bash -n "$TARGET_HOME/.bash_profile"
    fi
    if [[ -f "$TARGET_HOME/.bash_logout" ]]; then
        bash -n "$TARGET_HOME/.bash_logout"
    fi

    log "Installed and validated the curated Bash startup files."
}

install_fastfetch_and_helpers() {
    local local_bin="$TARGET_HOME/.local/bin"
    local fastfetch_config="$TARGET_HOME/.config/fastfetch"
    local ff_blue_source="$REPO_ROOT/home-dir/.local/bin/ff-blue"
    local temporary=""
    local target_command=""

    backup_path "$fastfetch_config"
    mkdir -p -- "$fastfetch_config" "$local_bin"
    copy_dir_contents \
        "$REPO_ROOT/home-dir/.config/fastfetch" \
        "$fastfetch_config"

    if [[ -f "$ff_blue_source" ]]; then
        copy_file "$ff_blue_source" "$local_bin/ff-blue" 0755
    else
        temporary="$(make_temp_file)"
        register_temp_path "$temporary"
        cat >"$temporary" <<'EOF_FF_BLUE'
#!/usr/bin/env bash
set -Eeuo pipefail
exec fastfetch "$@"
EOF_FF_BLUE
        install -m 0755 "$temporary" "$local_bin/ff-blue"
        warn "Captured ff-blue wrapper was absent; installed a minimal Fastfetch wrapper."
    fi

    # Support both Debian and Arch binary names for these two Debian packages.
    # Stable per-user links let the existing Arch-style aliases keep working.
    if target_command="$(command -v batcat 2>/dev/null)"; then
        ln -sfn -- "$target_command" "$local_bin/bat"
    elif target_command="$(command -v bat 2>/dev/null)"; then
        ln -sfn -- "$target_command" "$local_bin/bat"
    else
        warn "Neither batcat nor bat is installed."
    fi

    if target_command="$(command -v fdfind 2>/dev/null)"; then
        ln -sfn -- "$target_command" "$local_bin/fd"
    elif target_command="$(command -v fd 2>/dev/null)"; then
        ln -sfn -- "$target_command" "$local_bin/fd"
    else
        warn "Neither fdfind nor fd is installed."
    fi

    if command -v fastfetch >/dev/null 2>&1; then
        fastfetch --version | head -n 1 | tee -a "$LOG_FILE"
    else
        warn "Fastfetch is unavailable after the package stage."
    fi
}

refresh_font_cache() {
    # Fonts come from the package inventory and the captured home tree.
    # Do not download or verify separate font archives during desktop setup.
    if command -v fc-cache >/dev/null 2>&1; then
        fc-cache >/dev/null 2>&1 || warn "Font cache refresh failed; continuing."
    fi
    log "Using fonts already installed on the system."
}

verify_terminal_environment() {
    local expected_command=""
    local status=""
    local actual=""
    local report_dir="$STATE_DIR/reports"

    mkdir -p -- "$report_dir"
    REPORT_FILE="$report_dir/terminal-$RUN_ID.tsv"
    printf 'category\tsubject\tstatus\tdetail\n' >"$REPORT_FILE"

    for expected_command in fastfetch eza zoxide starship pyenv; do
        if command -v "$expected_command" >/dev/null 2>&1; then
            log "Terminal command available: $expected_command"
            status="PASS"
            actual="$(command -v "$expected_command")"
        else
            warn "Terminal command unavailable: $expected_command"
            status="WARN"
            actual="not found"
        fi
        printf 'command\t%s\t%s\t%s\n' \
            "$expected_command" "$status" "$actual" >>"$REPORT_FILE"
    done

    log "Terminal verification report: $REPORT_FILE"
    log "Open a new terminal or run: exec bash"
}

main() {
    require_regular_user
    require_arch
    assert_repo_path "configs"

    log "Installing the curated terminal environment."
    install_shell_configuration
    install_fastfetch_and_helpers
    refresh_font_cache
    verify_terminal_environment
    log "Terminal setup stage complete."
}

if [[ "${RICE_SOURCE_ONLY:-0}" != "1" ]]; then
    main "$@"
fi
