#!/bin/zsh
# MadoriSpike を open 経由で起動し（許可の主体をアプリ自身にするため）、結果を表示する。
# 例: ./run.sh status / ./run.sh dump / ./run.sh frame 1234 -1800 900
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
OUT="out/$(date +%Y%m%d-%H%M%S)-$1.json"
open -W -n build/MadoriSpike.app --stdout "$PWD/$OUT" --stderr "$PWD/out/stderr.log" --args "$@"
cat "$OUT"
