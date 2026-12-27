#!/usr/bin/env bash
# Install system-side components in arch-chroot and register the first-login
# user-session continuation without running graphical commands in chroot.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REQUESTED_TARGET_USER="${RICE_TARGET_USER:-ibrahim}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --target-user)
            REQUESTED_TARGET_USER="${2:?Missing value for --target-user}"
            shift 2
            ;;
        *)
            printf 'Unknown argument for chroot preinstall: %s\n' "$1" >&2
            exit 2
            ;;
    esac
done

export RICE_TARGET_USER="$REQUESTED_TARGET_USER"
source "$SCRIPT_DIR/00-common.sh"

if [[ "$EUID" -ne 0 ]]; then
    fail "15-chroot-preinstall.sh must run as root inside arch-chroot."
fi

if ! id "$TARGET_USER" >/dev/null 2>&1; then
    fail "Target user does not exist: $TARGET_USER"
fi

target_can_read_repo() {
    runuser -u "$TARGET_USER" -- env -C "$TARGET_HOME" \
        test -r "$REPO_ROOT/scripts/01-restore-home-directory.sh"
}

stage_accessible_repo() {
    local target_repo="$TARGET_HOME/archRicePack"
    local source_repo="$REPO_ROOT"

    if target_can_read_repo; then
        return 0
    fi

    [[ "$target_repo" == "$TARGET_HOME/archRicePack" ]] ||
        fail "Refusing an unexpected chroot repository destination: $target_repo"
    if [[ "$source_repo" != "$target_repo" ]]; then
        log "Repository is not accessible to $TARGET_USER; staging it at $target_repo."
        rm -rf -- "$target_repo"
        cp -a -- "$source_repo" "$target_repo"
    fi

    chown -R "$TARGET_USER:$TARGET_GROUP" "$target_repo"
    find "$target_repo" -type d -exec chmod u+rwx {} +
    chmod u+rx "$target_repo/install-rice.sh" \
        "$target_repo/installation/"*.sh "$target_repo/scripts/"*.sh

    REPO_ROOT="$target_repo"
    ROOT_DIR="$target_repo"
    export REPO_ROOT ROOT_DIR
    target_can_read_repo ||
        fail "The staged repository is still inaccessible to $TARGET_USER: $target_repo"
}

stage_accessible_repo

log "Starting archRicePack chroot-safe preinstall for user: $TARGET_USER"
log "Target home: $TARGET_HOME"

log "Restoring the captured home directory before package or desktop changes."
as_target_user bash "$REPO_ROOT/scripts/01-restore-home-directory.sh"

log "Reconciling the complete base system to the GNOME 48/X11 Arch snapshot."
bash "$REPO_ROOT/scripts/02-pin-gnome-x11.sh" --reconcile

copy_dir_root_to_user() {
    local src="$1"
    local dest="$2"

    if [[ -d "$src" ]]; then
        mkdir -p "$dest"
        cp -r "$src"/. "$dest"/
        chown -R "$TARGET_USER:$TARGET_GROUP" "$dest"
        log "Copied directory: $src -> $dest"
    else
        warn "Directory missing, skipped: $src"
    fi
}

copy_file_root_to_user() {
    local src="$1"
    local dest="$2"

    if [[ -f "$src" ]]; then
        mkdir -p "$(dirname "$dest")"
        cp "$src" "$dest"
        chown "$TARGET_USER:$TARGET_GROUP" "$dest"
        log "Copied file: $src -> $dest"
    else
        warn "File missing, skipped: $src"
    fi
}

log "Installing official desktop packages, Microsoft VS Code and optional AUR packages."
as_target_user bash "$REPO_ROOT/scripts/03-install-packages.sh" --mode desktop
bash "$REPO_ROOT/scripts/04-configure-gnome-x11.sh" --configure-only

log "Restoring user-side files that do not require a GNOME DBus session."

install -d -o "$TARGET_USER" -g "$TARGET_GROUP" \
    "$TARGET_HOME/.config" \
    "$TARGET_HOME/.local/bin" \
    "$TARGET_HOME/.local/share/icons" \
    "$TARGET_HOME/.local/share/applications" \
    "$TARGET_HOME/.local/share/gnome-shell/extensions" \
    "$TARGET_HOME/.local/share/nautilus-python/extensions"

while IFS= read -r -d '' extension_source; do
    [[ -f "$extension_source/metadata.json" ]] || continue
    extension_uuid="$(basename -- "$extension_source")"
    copy_dir_root_to_user \
        "$extension_source" \
        "$TARGET_HOME/.local/share/gnome-shell/extensions/$extension_uuid"
done < <(find "$REPO_ROOT/configs/extensions" -mindepth 1 -maxdepth 1 -type d -print0)


chmod +x "$TARGET_HOME/.local/bin/"* 2>/dev/null || true

# everything under this is done
log "Enabling system services for first boot."
systemctl enable NetworkManager.service || true
systemctl enable gdm.service || true
systemctl set-default graphical.target || true

log "Creating first-login user-session autostart."

install -d -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config/autostart" "$TARGET_HOME/.local/bin"

cat > "$TARGET_HOME/.local/bin/arch-rice-postlogin-runner" <<'RUNNER'
#!/usr/bin/env bash
set -Eeuo pipefail

LOG="$HOME/arch-rice-postlogin-$(date +%Y%m%d-%H%M%S).log"

{
    echo "[INFO] archRicePack post-login stage started."
    cd "$HOME/archRicePack"
    ./install-rice.sh --user-session
    echo "[INFO] archRicePack post-login stage complete."
} 2>&1 | tee -a "$LOG"

mkdir -p "$HOME/.config/autostart"
if [[ -f "$HOME/.config/autostart/arch-rice-postlogin.desktop" ]]; then
    mv "$HOME/.config/autostart/arch-rice-postlogin.desktop" "$HOME/.config/autostart/arch-rice-postlogin.desktop.done" || true
fi

if command -v notify-send >/dev/null 2>&1; then
    notify-send "archRicePack" "Post-login rice stage completed. Reboot once if icons/cache look stale." || true
fi
RUNNER

chmod +x "$TARGET_HOME/.local/bin/arch-rice-postlogin-runner"

cat > "$TARGET_HOME/.config/autostart/arch-rice-postlogin.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=archRicePack Post-Login Apply
Comment=Apply GNOME user-session rice settings after first login
Exec=/home/ibrahim/.local/bin/arch-rice-postlogin-runner
X-GNOME-Autostart-enabled=true
Terminal=true
Hidden=false
DESKTOP

# Make Exec user-specific.
sed -i "s|/home/ibrahim|$TARGET_HOME|g" "$TARGET_HOME/.config/autostart/arch-rice-postlogin.desktop"

chown -R "$TARGET_USER:$TARGET_GROUP" \
    "$TARGET_HOME/.config/autostart" \
    "$TARGET_HOME/.local/bin/arch-rice-postlogin-runner"

log "Chroot preinstall complete."
log "Next: exit chroot, reboot, and log into GNOME as $TARGET_USER."
log "The user-session stage will run automatically once from autostart."
