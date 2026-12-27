#!/usr/bin/env bash
# Offline checks for normal-user package selection and failure handling.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
export XDG_STATE_HOME="$tmp/state" ROOT_DIR="$PWD"
source scripts/00-common.sh
TARGET_HOME="$tmp"
# Make the tests independent of locally installed Code and yay commands.
command() {
    if [[ "$1" == -v && ( "$2" == code || "$2" == yay ) ]]; then
        return 1
    fi
    builtin command "$@"
}
pacman() { [[ "$1" == -Q || "$2" == "${installed:-}" ]]; }
git() { printf '%s\n' "$4" >> "$tmp/clones"; }
yay() { touch "$tmp/unexpected"; return 1; }
makepkg() {
    [[ "$PACMAN" == /usr/bin/pacman && "$1" == -si ]] || return 1
    if [[ "$name" == archrice-vscode-bin ]]; then
        cmp PKGBUILD "$ROOT_DIR/packages/$name/PKGBUILD" || return 1
    fi
    echo "$name" >> "$tmp/builds"
    [[ "$name" != preload ]]
}
source <(sed -n '/^read_package_file() {/,/^}/p; /^install_desktop_extras() {/,/^}/p' scripts/03-install-packages.sh)
install_desktop_extras
diff -u <(printf '%s\n' archrice-vscode-bin google-chrome preload yay-bin) "$tmp/builds"
diff -u <(printf 'https://aur.archlinux.org/%s.git\n' google-chrome preload yay-bin) "$tmp/clones"
if install_desktop_recipe gcc-fast-optimized; then exit 1; fi
installed=archrice-vscode-bin install_desktop_recipe archrice-vscode-bin
[[ ! -e "$tmp/unexpected" && $(wc -l < "$tmp/builds") == 4 ]]
[[ -z "$(ls -A "$TARGET_HOME/.cache/rice-aur-builds")" ]]
! grep -qx visual-studio-code-bin packages/rice-aur-core.txt || exit 1
echo "Desktop recipe checks passed."
