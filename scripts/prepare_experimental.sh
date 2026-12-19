#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/source/openwrt-experimental"; BRANCH="${OPENWRT_EXPERIMENTAL_BRANCH:-main}"
mkdir -p "$ROOT/source"
if [[ ! -d "$SRC/.git" ]]; then git clone --depth 1 --branch "$BRANCH" https://github.com/openwrt/openwrt.git "$SRC"; else git -C "$SRC" pull --ff-only; fi
cd "$SRC"
if ! grep -Eq '^KERNEL_PATCHVER:=6\.18([[:space:]]|$)' target/linux/bcm53xx/Makefile; then
  echo "STOP: this source tree does not select Linux 6.18 for bcm53xx."
  echo "Port complete generic + bcm53xx kernel patches first; do not only change KERNEL_PATCHVER."
  exit 2
fi
[[ -d target/linux/bcm53xx/patches-6.18 ]] || { echo "STOP: missing bcm53xx patches-6.18"; exit 2; }
echo "Prerequisites found; still requires patch review and K3 hardware validation."
