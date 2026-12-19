#!/bin/sh
# Run on K3 itself. Read-only only; does not write flash.
set -eu
echo '=== RELEASE ==='; cat /etc/openwrt_release 2>/dev/null || true
echo '=== KERNEL ==='; uname -a
echo '=== BOARD ==='; ubus call system board 2>/dev/null || true
echo '=== DEVICE TREE ==='; tr '\000' '\n' </proc/device-tree/compatible 2>/dev/null || true
echo '=== MTD ==='; cat /proc/mtd 2>/dev/null || true
echo '=== MODULES ==='; lsmod | grep -Ei 'brcm|cfg80211|mac80211' || true
echo '=== BCM4366 FIRMWARE ==='; ls -lh /lib/firmware/brcm/brcmfmac4366c* 2>/dev/null || true
echo '=== WIFI ==='; iw dev 2>/dev/null || true
echo '=== UCI WIFI (keys redacted) ==='; uci show wireless 2>/dev/null | sed -E "s/(\\.key=).*/\\1'REDACTED'/"
echo '=== LOG ==='; dmesg | grep -Ei 'brcm|4366|firmware|nand|mtd|ubi|pcie' | tail -160 || true
