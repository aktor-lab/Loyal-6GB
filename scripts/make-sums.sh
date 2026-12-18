#!/usr/bin/env bash
# Prints the checksum list for every file in this repository (except SHA256SUMS itself) to stdout.
# It never writes a file. To refresh the list: ./scripts/make-sums.sh > SHA256SUMS.new, review it, then replace SHA256SUMS yourself.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"
cd "$ROOT_DIR"
find . -type f \
  ! -path './.git/*' ! -path './work/*' ! -path '*/__pycache__/*' \
  ! -name SHA256SUMS ! -name SHA256SUMS.new ! -name .DS_Store -print \
  | sed 's|^\./||' | LC_ALL=C sort \
  | while IFS= read -r f; do
      printf '%s  %s\n' "$(sha256_of "$f")" "$f"
    done
