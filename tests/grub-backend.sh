#!/usr/bin/env bash
# Host test: mock grub-mkconfig and grub-script-check without modifying /boot.
set -Eeuo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
# Import only the function; never run the real root installer.
source <(sed -n '/^configure_grub_backend() {$/,/^}$/p' "$root/installation/install-arch-bootloader.sh")
log() { :; }
fail() { return 1; }
grub-mkconfig() {
    if [[ "${FAIL_GEN:-0}" == 1 ]]; then return 1; fi
    if [[ "${BAD_GEN:-0}" == 1 ]]; then
        printf 'set timeout_style=menu\nset timeout=3\n' > "$2"
    else
        printf 'set timeout_style=hidden\nset timeout=1\nmenuentry Arch {}\n' > "$2"
    fi
}
grub-script-check() { [[ "${FAIL_CHECK:-0}" != 1 ]]; }
defaults="$temp/grub"
config="$temp/grub.cfg"
printf 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"\nGRUB_TIMEOUT=5\nGRUB_TIMEOUT_STYLE=menu\nGRUB_DISABLE_OS_PROBER=false\n' >"$defaults"
printf 'known-good menu\n' >"$config"
cp "$defaults" "$temp/orig-defaults"
cp "$config" "$temp/orig-config"
configure_grub_backend "$defaults" "$config"
grep -Fxq 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"' "$defaults"
grep -Fxq 'GRUB_TIMEOUT=1' "$defaults"
grep -Fxq 'GRUB_TIMEOUT_STYLE=hidden' "$defaults"
grep -Fxq 'GRUB_DISABLE_OS_PROBER=true' "$defaults"
cmp "$defaults.pre-arch-rice-backend" "$temp/orig-defaults"
cmp "$config.pre-arch-rice-backend" "$temp/orig-config"
cp "$defaults" "$temp/saved-defaults"
cp "$config" "$temp/saved-config"
configure_grub_backend "$defaults" "$config"
cmp "$temp/saved-defaults" "$defaults"
cmp "$temp/saved-config" "$config"
for failure in FAIL_GEN BAD_GEN FAIL_CHECK; do
    printf -v "$failure" 1
    if configure_grub_backend "$defaults" "$config"; then
        echo "Expected failure: $failure" >&2; exit 1
    fi
    cmp "$temp/saved-defaults" "$defaults"
    cmp "$temp/saved-config" "$config"
    unset "$failure"
done
echo 'PASS: GRUB backend configuration, backup, idempotency, and 3 rollback cases'
