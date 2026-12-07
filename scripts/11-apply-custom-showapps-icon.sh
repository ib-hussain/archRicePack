#!/usr/bin/env bash
# Compatibility entry point for the removed icon-patching stage. The Show
# Applications icon is part of arch-style-dock@ib-hussain, installed by the
# inventory-driven extension stage together with its companion extensions.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$SCRIPT_DIR/04-setup-extensions.sh" "$@"
