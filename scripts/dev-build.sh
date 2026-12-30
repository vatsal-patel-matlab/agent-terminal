#!/usr/bin/env bash
# Fast iteration: debug binary only (no .app, no release optimizations).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
swift build
echo "Run: $ROOT/.build/debug/AgentTerminal"