#!/usr/bin/env bash
# Optional, independent Ollama + Open WebUI installer for Arch and Arch WSL.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_normal_user
require_arch

if [[ "${SKIP_LOCAL_AI:-0}" == "1" ]]; then
    warn "SKIP_LOCAL_AI=1 set. Skipping Ollama/Open WebUI setup."
    exit 0
fi

have_systemd || {
    if is_wsl; then
        fail "Enable systemd in /etc/wsl.conf, run 'wsl --shutdown' in PowerShell, reopen Arch WSL, and rerun this script."
    fi
    fail "systemd must be running before Ollama and Docker can be configured."
}

for package_name in ollama docker docker-compose curl openssl xdg-utils; do
    install_pacman_package "$package_name" ||
        fail "Could not install Local AI prerequisite: $package_name"
    pacman -Q "$package_name" >/dev/null 2>&1 ||
        fail "Local AI prerequisite is not installed: $package_name"
done

log "Configuring Ollama for the local Docker bridge."
override_file="$(make_temp_file)"
register_temp_path "$override_file"
cat >"$override_file" <<'OLLAMA_SERVICE'
[Service]
Environment="OLLAMA_HOST=0.0.0.0:11434"
Environment="OLLAMA_KEEP_ALIVE=5m"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
OLLAMA_SERVICE
run_root install -Dm644 \
    "$override_file" \
    /etc/systemd/system/ollama.service.d/override.conf

run_root systemctl daemon-reload
run_root systemctl enable --now ollama.service
run_root systemctl restart ollama.service
run_root systemctl enable --now docker.service

if getent group docker >/dev/null 2>&1; then
    run_root usermod -aG docker "$TARGET_USER"
fi

log "Waiting for the Ollama API."
wait_for_url http://127.0.0.1:11434/api/tags 60 2 ||
    fail "Ollama did not become reachable. Check: journalctl -u ollama -e"

if [[ -n "${OLLAMA_MODELS:-}" ]]; then
    IFS=',' read -r -a models <<<"$OLLAMA_MODELS"
else
    models=("gemma3:1b" "qwen2.5-coder:3b")
fi

for model in "${models[@]}"; do
    model="${model#"${model%%[![:space:]]*}"}"
    model="${model%"${model##*[![:space:]]}"}"
    [[ -n "$model" ]] || continue
    log "Pulling Ollama model: $model"
    ollama pull "$model" || warn "Model pull failed and can be retried later: $model"
done

OPENWEBUI_PORT="${OPENWEBUI_PORT:-3000}"
[[ "$OPENWEBUI_PORT" =~ ^[0-9]+$ ]] &&
    ((OPENWEBUI_PORT >= 1024 && OPENWEBUI_PORT <= 65535)) ||
    fail "OPENWEBUI_PORT must be between 1024 and 65535."

OPENWEBUI_IMAGE="${OPENWEBUI_IMAGE:-ghcr.io/open-webui/open-webui:main}"
OPENWEBUI_CONFIG_DIR="$TARGET_HOME/.config/archRicePack"
OPENWEBUI_ENV="$OPENWEBUI_CONFIG_DIR/openwebui.env"
mkdir -p -- "$OPENWEBUI_CONFIG_DIR"

WEBUI_SECRET_KEY=""
if [[ -f "$OPENWEBUI_ENV" ]]; then
    WEBUI_SECRET_KEY="$(
        sed -n 's/^WEBUI_SECRET_KEY=\([0-9a-fA-F]\{64\}\)$/\1/p' \
            "$OPENWEBUI_ENV" | head -n 1
    )"
fi
[[ -n "$WEBUI_SECRET_KEY" ]] || WEBUI_SECRET_KEY="$(openssl rand -hex 32)"

umask 077
cat >"$OPENWEBUI_ENV" <<OPENWEBUI_CONFIG
OLLAMA_BASE_URL=http://host.docker.internal:11434
WEBUI_SECRET_KEY=$WEBUI_SECRET_KEY
OPENWEBUI_CONFIG
chmod 0600 "$OPENWEBUI_ENV"
umask 022

log "Installing the Open WebUI container while preserving its data volume."
run_root docker pull "$OPENWEBUI_IMAGE"
if run_root docker container inspect open-webui >/dev/null 2>&1; then
    run_root docker rm -f open-webui
fi

run_root docker run -d \
    --name open-webui \
    --restart unless-stopped \
    -p "$OPENWEBUI_PORT:8080" \
    --add-host host.docker.internal:host-gateway \
    --env-file "$OPENWEBUI_ENV" \
    -v open-webui:/app/backend/data \
    "$OPENWEBUI_IMAGE"

wait_for_url "http://127.0.0.1:$OPENWEBUI_PORT/ready" 120 2 ||
    fail "Open WebUI did not become ready. Check: sudo docker logs open-webui"

create_openwebui_launcher() {
    local application_dir="$TARGET_HOME/.local/share/applications"
    local icon_dir="$TARGET_HOME/.local/share/icons/apps"
    local icon_name="applications-internet"
    local icon_source="$REPO_ROOT/assets/arch-icons/open-webui.svg"
    local desktop_file="$application_dir/openwebui.desktop"

    mkdir -p -- "$TARGET_HOME/.local/bin" "$application_dir" "$icon_dir"
    if [[ -f "$icon_source" ]]; then
        install -Dm644 "$icon_source" "$icon_dir/openwebui.svg"
        icon_name="openwebui"
    fi

    cat >"$TARGET_HOME/.local/bin/openwebui-launcher" <<LAUNCHER
#!/usr/bin/env bash
set -Eeuo pipefail
url="http://127.0.0.1:$OPENWEBUI_PORT"
if command -v google-chrome-stable >/dev/null 2>&1; then
    exec google-chrome-stable --app="\$url" --class=OpenWebUI
fi
exec xdg-open "\$url"
LAUNCHER
    chmod 0755 "$TARGET_HOME/.local/bin/openwebui-launcher"

    cat >"$desktop_file" <<DESKTOP
[Desktop Entry]
Type=Application
Version=1.0
Name=Open WebUI
Comment=Local AI chat interface powered by Ollama
Exec=$TARGET_HOME/.local/bin/openwebui-launcher
Icon=$icon_name
Terminal=false
Categories=Utility;
StartupNotify=true
DESKTOP
    chmod 0755 "$desktop_file"
    update-desktop-database "$application_dir" >/dev/null 2>&1 || true
}

pin_openwebui_if_x11() {
    [[ "${XDG_SESSION_TYPE:-}" == "x11" ]] || return 0
    have_user_session || return 0
    command -v gsettings >/dev/null 2>&1 || return 0

    python3 - <<'PY'
import ast
import subprocess

schema = "org.gnome.shell"
key = "favorite-apps"
target = "openwebui.desktop"
raw = subprocess.check_output(["gsettings", "get", schema, key], text=True).strip()
if raw.startswith("@as "):
    raw = raw[4:]
try:
    favorites = ast.literal_eval(raw)
except (SyntaxError, ValueError):
    favorites = []
if not isinstance(favorites, list):
    favorites = []
if target not in favorites:
    favorites.append(target)
rendered = "[" + ", ".join(repr(item) for item in favorites) + "]"
subprocess.run(["gsettings", "set", schema, key, rendered], check=True)
PY
}

create_openwebui_launcher
pin_openwebui_if_x11

log "Local AI setup is complete."
log "Open WebUI: http://127.0.0.1:$OPENWEBUI_PORT"
log "Docker group access becomes available to $TARGET_USER after the next login."
