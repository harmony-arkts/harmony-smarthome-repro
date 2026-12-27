#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/download_data.sh"
"$ROOT/scripts/reproduce_behavior.sh"
"$ROOT/scripts/reproduce_scale.sh"
"$ROOT/scripts/reproduce_scheduling.sh"
