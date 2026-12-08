#!/usr/bin/env bash
# Compatibility entry point. Extension installation and state now have one
# authoritative implementation and one pair of inventory files.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$SCRIPT_DIR/08-setup-extensions.sh" "$@"
