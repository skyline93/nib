#!/usr/bin/env bash
# Convenience launcher: run netstatus without installing it.
# Usage: ./netstatus [args]
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 -m netstatus "$@"
