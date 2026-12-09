#!/usr/bin/env bash
# Install the extension code captured in configs/extensions and apply the
# matching installed/enabled inventory exported from the reference desktop.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"

readonly EXTENSION_SOURCE="$REPO_ROOT/configs/extensions"
readonly INSTALLED_INVENTORY="$EXTENSION_SOURCE/installed.txt"
readonly ENABLED_INVENTORY="$EXTENSION_SOURCE/enabled.txt"
readonly EXTENSION_DEST="$TARGET_HOME/.local/share/gnome-shell/extensions"
readonly -a LEGACY_EXTENSION_UUIDS=(
    "arch-dock-icon@ib-hussain"
    "arch-native-dock@ib-hussain"
    "dash-to-dock@micxgx.gmail.com"
    "hidetopbar@mathieu.bidon.ca"
    "rice-dock@ib-hussain"
    "ubuntu-dock@ubuntu.com"
)
readonly -a SYSTEM_EXTENSION_UUIDS=(
    "user-theme@gnome-shell-extensions.gcampax.github.com"
)

STATE_ONLY=0
declare -a INSTALLED_UUIDS=()
declare -a ENABLED_UUIDS=()
declare -a DISABLED_UUIDS=()
declare -a CUSTOM_UUIDS=()
declare -a FAILURES=()

usage() {
    cat <<'USAGE'
Usage: 08-setup-extensions.sh [--state-only]

Reads configs/extensions/installed.txt and enabled.txt. Repository extension
directories are copied locally; Arch-packaged extensions are supplied by the
GNOME extension packages. The two inventory files are the desired final state.

Options:
  --state-only   Do not replace local extension code; only apply inventory state.
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --state-only)
            STATE_ONLY=1
            shift
            ;;
        --help | -h)
            usage
            exit 0
            ;;
        *)
            fail "Unknown extension-stage argument: $1"
            ;;
    esac
done

trim() {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s\n' "$value"
}

array_contains() {
    local needle="$1"
    shift
    local candidate=""

    for candidate in "$@"; do
        [[ "$candidate" == "$needle" ]] && return 0
    done
    return 1
}

read_uuid_inventory() {
    local source_file="$1"
    local destination_name="$2"
    local -n destination="$destination_name"
    local raw_line=""
    local uuid=""
    local -A seen=()

    [[ -f "$source_file" ]] ||
        fail "Extension inventory is missing: $source_file"

    destination=()
    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
        raw_line="${raw_line%%#*}"
        uuid="$(trim "$raw_line")"
        [[ -n "$uuid" ]] || continue

        [[ "$uuid" =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]] ||
            fail "Invalid extension UUID in $source_file: $uuid"
        [[ -z "${seen[$uuid]:-}" ]] ||
            fail "Duplicate extension UUID in $source_file: $uuid"

        seen["$uuid"]=1
        destination+=("$uuid")
    done <"$source_file"

    ((${#destination[@]} > 0)) ||
        fail "Extension inventory is empty: $source_file"
}

detect_gnome_major() {
    local version_output=""

    version_output="$(gnome-shell --version 2>/dev/null)" ||
        fail "Could not read the GNOME Shell version."
    if [[ "$version_output" =~ ([0-9]+)(\.[0-9]+)+ ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
    else
        fail "Could not parse the GNOME Shell version: $version_output"
    fi
}

validate_extension_source() {
    local source_dir="$1"
    local expected_uuid="$2"
    local shell_major="$3"

    python3 - "$source_dir/metadata.json" "$expected_uuid" "$shell_major" <<'PY'
import json
from pathlib import Path
import sys

metadata_path = Path(sys.argv[1])
expected_uuid = sys.argv[2]
shell_major = sys.argv[3]

try:
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
except (OSError, json.JSONDecodeError) as error:
    raise SystemExit(f"invalid metadata: {error}")

if metadata.get("uuid") != expected_uuid:
    raise SystemExit(
        f"metadata UUID is {metadata.get('uuid')!r}, expected {expected_uuid!r}"
    )

versions = {str(version) for version in metadata.get("shell-version", [])}
if shell_major not in versions:
    raise SystemExit(
        f"{expected_uuid} does not declare GNOME Shell {shell_major} support"
    )
PY
}

discover_custom_extensions() {
    local metadata_file=""
    local source_dir=""
    local uuid=""
    local -a metadata_files=()

    mapfile -d '' -t metadata_files < <(
        find "$EXTENSION_SOURCE" \
            -mindepth 2 \
            -maxdepth 2 \
            -type f \
            -name metadata.json \
            -print0 | sort -z
    )

    for metadata_file in "${metadata_files[@]}"; do
        source_dir="$(dirname -- "$metadata_file")"
        uuid="$(basename -- "$source_dir")"

        [[ -n "$uuid" ]] || continue
        array_contains "$uuid" "${INSTALLED_UUIDS[@]}" ||
            fail "Repository extension is absent from installed.txt: $uuid"
        CUSTOM_UUIDS+=("$uuid")
    done

    ((${#CUSTOM_UUIDS[@]} > 0)) ||
        fail "No repository extension source directories were found in $EXTENSION_SOURCE"
}

build_desired_states() {
    local uuid=""

    for uuid in "${ENABLED_UUIDS[@]}"; do
        array_contains "$uuid" "${INSTALLED_UUIDS[@]}" ||
            fail "enabled.txt contains an extension absent from installed.txt: $uuid"
    done

    DISABLED_UUIDS=()
    for uuid in "${INSTALLED_UUIDS[@]}"; do
        if ! array_contains "$uuid" "${ENABLED_UUIDS[@]}"; then
            DISABLED_UUIDS+=("$uuid")
        fi
    done
}

install_required_packages() {
    local package_name=""
    local -a required_packages=(
        gnome-shell-extensions
        gnome-shell-extension-appindicator
        gnome-shell-extension-desktop-icons-ng
        glib2
        gnome-menus
        libgtop
        python
        rsync
    )

    for package_name in "${required_packages[@]}"; do
        install_pacman_package "$package_name" ||
            fail "Could not install extension prerequisite: $package_name"
        pacman -Q "$package_name" >/dev/null 2>&1 ||
            fail "Extension prerequisite is not installed: $package_name"
    done
}

remove_local_extension() {
    local uuid="$1"
    local destination="$EXTENSION_DEST/$uuid"

    [[ -e "$destination" || -L "$destination" ]] || return 0
    backup_path "$destination"
    rm -rf -- "$destination"
    log "Removed obsolete or shadowing local extension: $uuid"
}

cleanup_extension_conflicts() {
    local uuid=""

    for uuid in "${LEGACY_EXTENSION_UUIDS[@]}"; do
        gnome-extensions disable "$uuid" >/dev/null 2>&1 || true
        remove_local_extension "$uuid"
    done

    # These UUIDs must resolve to the Arch package under /usr/share. A stale
    # per-user copy would silently override the current system extension.
    for uuid in "${SYSTEM_EXTENSION_UUIDS[@]}"; do
        remove_local_extension "$uuid"
    done
}

install_custom_extensions() {
    local shell_major="$1"
    local uuid=""
    local source_dir=""
    local destination=""

    mkdir -p -- "$EXTENSION_DEST"
    for uuid in "${CUSTOM_UUIDS[@]}"; do
        source_dir="$EXTENSION_SOURCE/$uuid"
        destination="$EXTENSION_DEST/$uuid"

        validate_extension_source "$source_dir" "$uuid" "$shell_major" ||
            fail "Extension metadata validation failed: $uuid"

        if [[ -e "$destination" || -L "$destination" ]]; then
            backup_path "$destination"
        fi
        mkdir -p -- "$destination"
        rsync -a --delete -- "$source_dir/" "$destination/"

        if [[ -d "$destination/schemas" ]]; then
            rm -f -- "$destination/schemas/gschemas.compiled"
            glib-compile-schemas --strict "$destination/schemas" ||
                fail "Schema compilation failed: $uuid"
        fi

        printf '%s\n' "archRicePack repository" >"$destination/.archRicePack-source"
        log "Installed repository extension: $uuid"
    done
}

extension_present() {
    local uuid="$1"
    local installed=""

    [[ -f "$EXTENSION_DEST/$uuid/metadata.json" ]] && return 0
    [[ -f "/usr/share/gnome-shell/extensions/$uuid/metadata.json" ]] && return 0
    installed="$(gnome-extensions list 2>/dev/null || true)"
    grep -Fqx -- "$uuid" <<<"$installed"
}

extension_enabled() {
    local uuid="$1"
    local state=""

    state="$(LC_ALL=C gnome-extensions info "$uuid" 2>/dev/null)" || return 1
    grep -Eq '^[[:space:]]*State:[[:space:]]*ACTIVE[[:space:]]*$' <<<"$state"
}

write_exact_extension_state() {
    python3 - "${ENABLED_UUIDS[@]}" -- "${DISABLED_UUIDS[@]}" <<'PY'
import subprocess
import sys

arguments = sys.argv[1:]
separator = arguments.index("--")
enabled = arguments[:separator]
disabled = arguments[separator + 1:]

def render(values):
    return "[" + ", ".join(repr(value) for value in values) + "]"

subprocess.run(
    ["gsettings", "set", "org.gnome.shell", "enabled-extensions", render(enabled)],
    check=True,
)
subprocess.run(
    ["gsettings", "set", "org.gnome.shell", "disabled-extensions", render(disabled)],
    check=True,
)
PY
}

apply_extension_state() {
    local uuid=""

    gs_set org.gnome.shell disable-user-extensions false
    write_exact_extension_state

    for uuid in "${ENABLED_UUIDS[@]}"; do
        if ! extension_present "$uuid"; then
            FAILURES+=("required enabled extension is missing: $uuid")
            continue
        fi
        if ! gnome-extensions enable "$uuid" >/dev/null 2>&1; then
            warn "Could not request activation of $uuid; check its GNOME Shell log."
        elif extension_enabled "$uuid"; then
            log "Active extension: $uuid"
        else
            warn "Extension $uuid is not active in this session. Its requested state is saved; log out and back in, then check the extension report if it remains inactive."
        fi
    done

    for uuid in "${DISABLED_UUIDS[@]}"; do
        if extension_present "$uuid"; then
            if gnome-extensions disable "$uuid" >/dev/null 2>&1; then
                log "Disabled extension: $uuid"
            else
                log "Persisted disabled state for next login: $uuid"
            fi
        else
            log "Persisted disabled state for unavailable extension: $uuid"
        fi
    done

    # gnome-extensions may not see freshly copied source until the next Shell
    # login. Restore the exact captured lists after its best-effort commands.
    write_exact_extension_state
}

write_extension_report() {
    local report_dir="$STATE_DIR/reports"
    local report_file="$report_dir/extensions-$RUN_ID.tsv"
    local uuid=""
    local desired=""
    local installed=""
    local enabled=""
    local state=""
    local source=""
    local location=""

    mkdir -p -- "$report_dir"
    printf 'uuid\tdesired\tsource\tinstalled\tactive\tgnome_state\tlocation\n' >"$report_file"

    for uuid in "${INSTALLED_UUIDS[@]}"; do
        desired="disabled"
        array_contains "$uuid" "${ENABLED_UUIDS[@]}" && desired="enabled"
        source="Arch package"
        location="/usr/share/gnome-shell/extensions/$uuid"
        if array_contains "$uuid" "${CUSTOM_UUIDS[@]}"; then
            source="repository"
            location="$EXTENSION_DEST/$uuid"
        fi

        installed="no"
        enabled="no"
        state="unavailable"
        extension_present "$uuid" && installed="yes"
        extension_enabled "$uuid" && enabled="yes"
        state="$(LC_ALL=C gnome-extensions info "$uuid" 2>/dev/null | sed -n 's/^[[:space:]]*State:[[:space:]]*//p' | head -n 1)" || true
        state="${state:-unavailable}"
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$uuid" "$desired" "$source" "$installed" "$enabled" "$state" "$location" \
            >>"$report_file"
    done

    gnome-extensions list 2>/dev/null | sort >"$report_dir/extensions-$RUN_ID-all.txt" || true
    gnome-extensions list --enabled 2>/dev/null | sort \
        >"$report_dir/extensions-$RUN_ID-enabled.txt" || true
    log "Extension inventory report: $report_file"
}

main() {
    local shell_major=""

    require_gnome_session
    require_arch
    require_command gnome-shell
    require_command gnome-extensions
    require_command gsettings
    require_command python3
    assert_repo_path "configs/extensions/installed.txt"
    assert_repo_path "configs/extensions/enabled.txt"

    read_uuid_inventory "$INSTALLED_INVENTORY" INSTALLED_UUIDS
    read_uuid_inventory "$ENABLED_INVENTORY" ENABLED_UUIDS
    build_desired_states
    discover_custom_extensions
    shell_major="$(detect_gnome_major)"
    [[ "$shell_major" == "48" ]] ||
        fail "Extension setup requires the pinned GNOME Shell 48; found $shell_major."
    cleanup_extension_conflicts

    if [[ "$STATE_ONLY" == "0" ]]; then
        install_required_packages
        require_command rsync
        require_command glib-compile-schemas
        install_custom_extensions "$shell_major"
    else
        log "State-only mode: repository extension files were not copied."
    fi

    apply_extension_state
    write_extension_report

    if ((${#FAILURES[@]} > 0)); then
        printf 'Extension setup problems:\n' >&2
        printf '  - %s\n' "${FAILURES[@]}" >&2
        fail "Required extension inventory could not be applied."
    fi

    log "GNOME extension setup complete. Log out and back in once to load copied extension code."
}

if [[ "${RICE_SOURCE_ONLY:-0}" != "1" ]]; then
    main "$@"
fi
