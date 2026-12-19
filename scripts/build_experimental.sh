#!/usr/bin/env bash
#
# 实验分支构建：目标 Linux 6.18，必须在完成 bcm53xx 补丁移植后使用。
set -euo pipefail

[[ "${ALLOW_EXPERIMENTAL_BUILD:-0}" == "1" ]] \
  || { echo "请先完成移植评审，再设置 ALLOW_EXPERIMENTAL_BUILD=1"; exit 2; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/source/openwrt-experimental"
OUT="$ROOT/output/experimental-6.18"
LOG_DIR="$ROOT/output/logs"
LOG="$LOG_DIR/build-experimental.log"

# shellcheck source=scripts/lib/build_log.sh
. "$ROOT/scripts/lib/build_log.sh"

[[ -d "$SRC/.git" ]] || { echo "请先运行 scripts/prepare_experimental.sh"; exit 2; }

cd "$SRC"
grep -Eq '^KERNEL_PATCHVER:=6\.18([[:space:]]|$)' target/linux/bcm53xx/Makefile \
  || { echo "bcm53xx 未配置为 6.18"; exit 2; }
[[ -d target/linux/bcm53xx/patches-6.18 ]] || { echo "缺少 6.18 补丁系列"; exit 2; }

# 准备 feed：与稳定版共用同一套逻辑，可重复执行。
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

# 覆盖写入，保证可重复执行。
if [[ "${ENABLE_PROXY_FEEDS:-0}" == "1" ]]; then
  cat "$ROOT/configs/k3-common.config" "$ROOT/configs/k3-experimental.config" \
      "$ROOT/configs/k3-proxy.config" > .config
else
  cat "$ROOT/configs/k3-common.config" "$ROOT/configs/k3-experimental.config" > .config
fi
make defconfig

# 编译详细度：s=打印完整编译命令（默认，失败时能看到真实报错）；1 或留空=安静档，日志更小。
VERBOSITY="${OPENWRT_VERBOSITY-s}"
VARG=()
[[ -n "$VERBOSITY" ]] && VARG=("V=$VERBOSITY")

mkdir -p "$LOG_DIR"
: > "$LOG"
echo "构建日志：$LOG"

echo "== 下载源码包 =="
if ! run_logged "$LOG" make -j"$(nproc)" download; then
  echo "错误：源码包下载失败。日志末尾："
  log_tail "$LOG" 40
  exit 3
fi

echo "== 编译实验固件（详细度 V=${VERBOSITY:-默认安静档}）=="
if ! run_logged "$LOG" make -j"$(nproc)" ${VARG[@]+"${VARG[@]}"}; then
  echo "错误：实验固件编译失败。完整日志见 $LOG，末尾如下："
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

echo "实验构建完成；真机测试通过前不作为日常固件。"
