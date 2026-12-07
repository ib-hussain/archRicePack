#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export RICE_BOOT_MODE=bios
exec bash "$SCRIPT_DIR/chroot-common.sh" "$@"
