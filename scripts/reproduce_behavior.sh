#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PYTHONPATH="$ROOT:${PYTHONPATH:-}"
for seed in 22 23 24; do
  python3 -m code.behavior.train --seed "$seed"
  python3 -m code.behavior.benchmark --seed "$seed" --format fp32
  python3 -m code.behavior.benchmark --seed "$seed" --format int8
 done
python3 -m code.behavior.report
