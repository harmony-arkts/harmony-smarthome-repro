#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MIRROR="$ROOT/data/_mirror"
if [ ! -d "$MIRROR/.git" ]; then
  rm -rf "$MIRROR"
  git clone --depth 1 --filter=blob:none --sparse https://github.com/dbouchabou/Fully-Convolutional-Network-Smart-Homes.git "$MIRROR"
fi
cd "$MIRROR"
git sparse-checkout set --skip-checks datasets/original_datasets.7z
EXPECTED="409ddec6a829f9efa1ae563946eaa4c6aed3bb59badff06a77fc552e49e4578c"
ACTUAL="$(shasum -a 256 datasets/original_datasets.7z | awk '{print $1}')"
if [ "$ACTUAL" != "$EXPECTED" ]; then
  echo "原始数据 SHA256 不匹配：$ACTUAL" >&2
  exit 1
fi
mkdir -p "$ROOT/data/source"
ROOT="$ROOT" python3 - <<'PY'
import os
import py7zr
root = os.environ['ROOT']
with py7zr.SevenZipFile(os.path.join(root, 'data/_mirror/datasets/original_datasets.7z')) as z:
    z.extractall(os.path.join(root, 'data/source'))
PY
printf 'CASAS 原始事件流已下载并校验。\n'
