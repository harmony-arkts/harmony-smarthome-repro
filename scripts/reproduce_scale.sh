#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PYTHONPATH="$ROOT:${PYTHONPATH:-}"
DEVICE="${DEVICE:-mps}"
for seed in 22 23 24; do
  python3 -m code.scale.run --seed "$seed" --device "$DEVICE"
 done
python3 -m code.scale.report
