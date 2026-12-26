#!/usr/bin/env bash
# Renders the real build to assets/screenshots/*.png (960 by 600) with one headless Chrome (tools/shots.mjs),
# then draws assets/cover.png (tools/make_cover.py). Needs google-chrome, node and python3 with PIL.
set -euo pipefail
cd "$(dirname "$0")/.."
tools/build.sh >/dev/null
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p assets/screenshots
rm -f assets/screenshots/*.png
node tools/shots.mjs build/web assets/screenshots "$tmp"
python3 tools/make_cover.py "$tmp/cover.png"
ls assets/screenshots
