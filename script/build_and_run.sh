#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${BUILD_CONFIGURATION:-release}"
cd "$ROOT"

case "${1:-}" in
  --verify|--build-only|"") ;;
  *) echo "usage: $0 [--verify|--build-only]" >&2; exit 2 ;;
esac
swift build -c "$MODE"
python3 script/bundle.py "$MODE" "${1:-}"
