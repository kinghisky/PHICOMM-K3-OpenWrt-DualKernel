#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/source/openwrt-stable"
TAG="${OPENWRT_STABLE_TAG:-v25.12.6}"
mkdir -p "$ROOT/source"
[[ -d "$SRC/.git" ]] || git clone https://github.com/openwrt/openwrt.git "$SRC"
git -C "$SRC" fetch --tags --prune
git -C "$SRC" checkout --detach "$TAG"
git -C "$SRC" describe --tags --always
