#!/usr/bin/env bash
#
# 稳定基线构建：OpenWrt 稳定版 tag（默认 v25.12.6），目标 bcm53xx / phicomm_k3。
# 可重复执行：每次重建 .config，不会重复追加配置或 feed。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/source/openwrt-stable"
OUT="$ROOT/output/stable"
LOG_DIR="$ROOT/output/logs"
LOG="$LOG_DIR/build-stable.log"

# shellcheck source=scripts/lib/build_log.sh
. "$ROOT/scripts/lib/build_log.sh"

[[ -d "$SRC/.git" ]] || { echo "请先运行 scripts/fetch_stable.sh"; exit 2; }

cd "$SRC"

# 准备 feed：按需追加第三方 feed、更新、清理重名旧包、安装（可重复执行）。
"$ROOT/scripts/setup_feeds.sh" "$SRC"

# 注入自定义文件覆盖层（files/）：自定义无线固件 + 默认中文语言设置。
# 该覆盖层在镜像打包阶段合入 rootfs，晚于软件包安装，故能覆盖同名文件。
if [[ -d "$ROOT/files" ]]; then
  mkdir -p "$SRC/files"
  cp -a "$ROOT/files/." "$SRC/files/"
  echo "== 已注入 files/ 覆盖层 =="
  find "$SRC/files" -type f -printf '  %P (%s 字节)\n' | sort
  if [[ -f "$SRC/files/lib/firmware/brcm/brcmfmac4366c-pcie.bin" ]]; then
    sha256sum "$SRC/files/lib/firmware/brcm/brcmfmac4366c-pcie.bin"
  fi
fi

# 用覆盖写入代替追加，避免多次运行后配置重复累积。
if [[ "${ENABLE_PROXY_FEEDS:-0}" == "1" ]]; then
  cat "$ROOT/configs/k3-common.config" "$ROOT/configs/k3-stable.config" \
      "$ROOT/configs/k3-proxy.config" > .config
else
  cat "$ROOT/configs/k3-common.config" "$ROOT/configs/k3-stable.config" > .config
fi
make defconfig

# 启用代理 feed 时确认插件确实进入构建。
if [[ "${ENABLE_PROXY_FEEDS:-0}" == "1" ]]; then
  grep -q '^CONFIG_PACKAGE_luci-app-passwall=y' .config \
    || { echo "luci-app-passwall 未被选中，请检查 configs/k3-proxy.config 与 feed 状态。"; exit 1; }
fi

grep -q '^CONFIG_TARGET_bcm53xx=y' .config
grep -q '^CONFIG_TARGET_bcm53xx_generic_DEVICE_phicomm_k3=y' .config

echo "内核补丁版本："
grep -E '^KERNEL_PATCHVER:=' target/linux/bcm53xx/Makefile || true
echo "K3 镜像规则："
grep -n -A14 -B2 'Device/phicomm_k3' target/linux/bcm53xx/image/Makefile || true

# 编译详细度：s=打印完整编译命令（默认，失败时能看到真实报错）；1 或留空=安静档，日志更小。
VERBOSITY="${OPENWRT_VERBOSITY-s}"
VARG=()
[[ -n "$VERBOSITY" ]] && VARG=("V=$VERBOSITY")

mkdir -p "$LOG_DIR"
: > "$LOG"
echo "构建日志：$LOG"
echo "（界面只显示短行，V=s 打印的超长编译命令行只写入该日志文件）"

echo "== 下载源码包 =="
if ! run_logged "$LOG" make -j"$(nproc)" download; then
  echo "错误：源码包下载失败。日志末尾："
  log_tail "$LOG" 40
  exit 3
fi

echo "== 编译固件（详细度 V=${VERBOSITY:-默认安静档}）=="
if ! run_logged "$LOG" make -j"$(nproc)" ${VARG[@]+"${VARG[@]}"}; then
  echo "错误：固件编译失败。完整日志见 $LOG，末尾如下："
  log_tail "$LOG" 40
  exit 4
fi

ART="$SRC/bin/targets/bcm53xx/generic"
[[ -d "$ART" ]] || { echo "缺少产物目录：$ART"; exit 1; }

mkdir -p "$OUT"
cp -av "$ART"/* "$OUT"/

(
  cd "$OUT"
  find . -maxdepth 1 -type f ! -name SHA256SUMS -print0 \
    | sort -z | xargs -0 -r sha256sum > SHA256SUMS
)

echo "构建结果：$OUT"
