#!/usr/bin/env bash
set -euo pipefail
SRC="${1:?Usage: $0 /path/to/openwrt}"
cd "$SRC"
grep -E '^KERNEL_PATCHVER:=' target/linux/bcm53xx/Makefile || true
grep -n -A16 -B2 'Device/phicomm_k3' target/linux/bcm53xx/image/Makefile || true
grep -RniE 'phicomm,k3|brcm,bcm47094|4366C0|brcmfmac|label = "(boot|nvram|phicomm|firmware)"' target/linux/bcm53xx 2>/dev/null | head -240 || true
