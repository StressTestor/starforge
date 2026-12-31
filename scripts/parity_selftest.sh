#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT"
resources="$ROOT/dist/StarforgeLab.app/Contents/Resources"
if [[ ! -x "$ROOT/StarforgeLab/Resources/bin/python3" ]]; then
  echo "Parity needs the private runtime. Prepare it with scripts/vendor_python.sh first." >&2
  exit 1
fi
BUILD_CONFIGURATION=release ./script/build_and_run.sh --build-only
STARFORGE_BUNDLE_RESOURCES="$resources" .build/release/StarforgeLabParity
