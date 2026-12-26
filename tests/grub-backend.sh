#!/usr/bin/env bash
# Host-only transaction test. Optionally provide GRUB_REFERENCE_ROOT containing
# the official Arch package's usr/bin/grub-mkconfig and etc/grub.d/00_header.
set -Eeuo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
SCRIPT_DIR="$root/installation"
source <(sed -n '/^configure_grub_backend() {$/,/^}$/p' "$root/installation/install-arch-bootloader.sh")
log() { :; }
warn() { :; }

grub-mkconfig() (
    if [[ "${FAIL_GEN:-0}" == 1 ]]; then exit 1; fi
    if [[ "${BAD_GEN:-0}" == 1 ]]; then
        printf 'set timeout_style=menu\nset timeout=3\n' > "$2"
        exit 0
    fi

    # Reproduce Arch GRUB's sourcing order. The previous regression tests
    # always emitted a hidden menu regardless of actual sourced settings!
    if [[ -n "${GRUB_REFERENCE_ROOT:-}" ]]; then
        sysconfdir="$(dirname -- "$(dirname -- "$defaults")")"
        source <(sed -n '/^if test -f \${sysconfdir}\/default\/grub ; then$/,/^done$/p' "$GRUB_REFERENCE_ROOT/usr/bin/grub-mkconfig")
        source <(sed -n '/^make_timeout ()$/,/^}$/p' "$GRUB_REFERENCE_ROOT/etc/grub.d/00_header")
        # The real generator runs under /bin/sh with -e, not nounset.
        (set +u; make_timeout "${GRUB_HIDDEN_TIMEOUT:-}" "${GRUB_TIMEOUT:-5}" "${GRUB_TIMEOUT_STYLE:-menu}") >"$2" || exit 1
    else
        source "$defaults"
        for dropin in "${defaults}.d"/*.cfg; do
            [[ -f "$dropin" ]] && source "$dropin"
        done
        printf 'if [ x$feature_timeout_style = xy ]; then\n  set timeout_style=%s\n  set timeout=%s\nfi\n' \
            "${GRUB_TIMEOUT_STYLE:-menu}" "${GRUB_TIMEOUT:-5}" >"$2"
    fi
    # Model the 30_os-prober hook refusing to scan only if configured true.
    printf '# GRUB_DISABLE_OS_PROBER=%s\nmenuentry Arch {}\n' \
        "${GRUB_DISABLE_OS_PROBER:-false}" >>"$2"
    cat >>"$2" <<EOF
background_image -m stretch "$GRUB_BACKGROUND"
### BEGIN /etc/grub.d/10_linux ###
set gfxpayload=$GRUB_GFXPAYLOAD_LINUX
echo 'Loading Linux linux-lts ...'
linux /vmlinuz-linux-lts root=/dev/vda2 $GRUB_CMDLINE_LINUX_DEFAULT
echo 'Loading initial ramdisk ...'
initrd /intel-ucode.img /initramfs-linux-lts.img
### END /etc/grub.d/10_linux ###
EOF
)
grub-script-check() { [[ "${FAIL_CHECK:-0}" != 1 ]]; }

mkdir -p "$temp/etc/default/grub.d" "$temp/boot/grub"
defaults="$temp/etc/default/grub"
config="$temp/boot/grub/grub.cfg"
legacy="$defaults.d/99-arch-rice-pack.cfg"
override="$defaults.d/zz-arch-rice-bootloader.cfg"
printf 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"\nGRUB_TIMEOUT=5\nGRUB_TIMEOUT_STYLE=menu\nGRUB_DISABLE_OS_PROBER=false\n' >"$defaults"
printf '# Existing user artwork settings\nGRUB_BACKGROUND="/boot/grub/bg.png"\nGRUB_TIMEOUT=3\nGRUB_TIMEOUT_STYLE=menu\nGRUB_DISABLE_OS_PROBER=false\nGRUB_HIDDEN_TIMEOUT=8\n' >"$legacy"
printf 'known-good menu\n' >"$config"
cp "$defaults" "$temp/orig-defaults"
cp "$config" "$temp/orig-config"
cp "$legacy" "$temp/orig-legacy"

# Failure before any existing override: remove only the newly created file.
FAIL_GEN=1
if configure_grub_backend "$defaults" "$config"; then
    echo 'Expected first-generation failure' >&2; exit 1
fi
unset FAIL_GEN
[[ ! -e "$override" ]]
cmp "$temp/orig-defaults" "$defaults"
cmp "$temp/orig-config" "$config"

# A successful install must win against the old contradictory drop-in.
configure_grub_backend "$defaults" "$config"
grep -Fxq 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"' "$defaults"
grep -Fxq 'GRUB_TIMEOUT=1' "$defaults"
grep -Fxq 'GRUB_TIMEOUT_STYLE=hidden' "$override"
grep -Fxq 'GRUB_DISABLE_OS_PROBER=true' "$override"
grep -Eq '^[[:space:]]*set timeout_style=hidden$' "$config"
grep -Eq '^[[:space:]]*set timeout=1$' "$config"
grep -Fxq '# GRUB_DISABLE_OS_PROBER=true' "$config"
grep -Fxq 'linux /vmlinuz-linux-lts root=/dev/vda2 quiet splash plymouth.use-simpledrm' "$config"
! grep -q 'Loading ' "$config" || exit 1
cmp "$temp/orig-legacy" "$legacy"
cmp "$defaults.pre-arch-rice-backend" "$temp/orig-defaults"
cmp "$config.pre-arch-rice-backend" "$temp/orig-config"
cp "$defaults" "$temp/saved-defaults"
cp "$config" "$temp/saved-config"
cp "$override" "$temp/saved-override"

# Repeated installs should be byte-identical.
configure_grub_backend "$defaults" "$config"
cmp "$temp/saved-defaults" "$defaults"
cmp "$temp/saved-config" "$config"
cmp "$temp/saved-override" "$override"

# Failed generation, syntax errors, and rejected menu policy preserve all
# three active files, including the existing managed override.
for failure in FAIL_GEN BAD_GEN FAIL_CHECK; do
    printf -v "$failure" 1
    if configure_grub_backend "$defaults" "$config"; then
        echo "Expected failure: $failure" >&2; exit 1
    fi
    cmp "$temp/saved-defaults" "$defaults"
    cmp "$temp/saved-config" "$config"
    cmp "$temp/saved-override" "$override"
    unset "$failure"
done

# A later user policy must never be silently overwritten.
later="$defaults.d/zzz-user-policy.cfg"
printf 'GRUB_TIMEOUT_STYLE=menu\nGRUB_TIMEOUT=9\nGRUB_DISABLE_OS_PROBER=false\n' >"$later"
if configure_grub_backend "$defaults" "$config"; then
    echo 'Expected later user-policy conflict' >&2; exit 1
fi
cmp "$temp/saved-defaults" "$defaults"
cmp "$temp/saved-config" "$config"
cmp "$temp/saved-override" "$override"
grep -Fxq 'GRUB_TIMEOUT=9' "$later"
echo 'PASS: conflicting GRUB drop-ins, actual effective policy, backups, idempotency, first-install and subsequent rollback cases'
