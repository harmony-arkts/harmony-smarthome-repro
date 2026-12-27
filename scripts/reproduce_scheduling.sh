#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/code/scheduling"
python3 simulate.py --out $ROOT/results/scheduling/sim_out --seeds 30
python3 analyze.py --data $ROOT/results/scheduling/sim_out --out $ROOT/results/scheduling/sim_out
python3 sensitivity.py --seeds 30 --out $ROOT/results/scheduling/sensitivity
