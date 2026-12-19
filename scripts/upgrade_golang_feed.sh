#!/usr/bin/env bash
#
# 升级 OpenWrt 的 Go 工具链（golang feed 包）。
#
# 背景
# ----
# OpenWrt v25.12.6 的官方 packages feed 已把 golang 重构成“版本化多包”：
#     feeds/packages/lang/golang/
#       ├─ golang/          （元包，HOST_BUILD_DEPENDS:=golang1.27/host，本身不提供 golang/host）
#       ├─ golang1.26/      （提供 golang1.26/host）
#       ├─ golang1.27/      （提供 golang1.27/host）
#       ├─ golang-bootstrap/
#       └─ golang-*.mk
# 即官方 feed 只提供 golang1.27/host，不再提供裸名 golang/host。
#
# 但 passwall / openclash 生态里的 Go 程序仍统一写 PKG_BUILD_DEPENDS:=golang/host，
# 在这套多包结构下会报：
#     WARNING: Makefile '...' has a build dependency on 'golang/host', which does not exist
# 缺失 BUILD_DEPENDS 会让生成的 tmp/.config-package.in 损坏，defconfig 报多行
#     tmp/.config-package.in:NNNNN: syntax error
# 并以 make defconfig Error 1 中止。
#
# 此外 OpenWrt 固定 GOTOOLCHAIN=local，go 命令不会自行下载新工具链；当第三方滚动
# feed 里的 Go 程序在 go.mod 声明的最低 Go 高于自带版本时，configure 阶段还会报：
#     go: ../../go.mod requires go >= X (running go Y; GOTOOLCHAIN=local)
#
# 实测（2026-12）各 Go 程序 go.mod 的最低要求：
#     xray-core    26.11.9   go 1.27      <- 决定下限
#     v2ray-plugin 5.57.0    go 1.26.11
#     sing-box     1.14.9    go 1.26.0
#     hysteria     2.14.1    go 1.26.0
#     xray-plugin  1.8.24    go 1.25
#     geoview      0.2.9     go 1.25.0
#
# 做法（与社区长期验证的用法一致）
# --------------------------------
# 用 sbwml/packages_lang_golang 整仓替换 feeds/packages/lang/golang。该仓库根目录
# 就是一个标准单包 feed 目录，必须“整仓”落到 feeds/packages/lang/golang：
#     feeds/packages/lang/golang/
#       ├─ golang/Makefile      （PKG_NAME:=golang，提供 golang/host，满足旧依赖名）
#       ├─ golang-package.mk   ┤
#       ├─ golang-compiler.mk  │  被 golang/Makefile 以 include ../golang-*.mk 引用
#       ├─ golang-values.mk    │
#       ├─ golang-host-build.mk
#       └─ golang-build.sh
# 即最终 Makefile 路径为 feeds/packages/lang/golang/golang/Makefile，包名为 golang。
#
# 重要时序
# --------
# feeds 的包索引（feeds/packages.index）由 `scripts/feeds update` 在“拉取之后”用
# scan.mk 扫描 feeds/packages 生成；`feeds install` 只按既有索引建符号链接、不会重扫。
# 因此替换目录后必须重建索引（scripts/feeds update -i packages，只重建不 git pull），
# 否则 install -a 仍会安装索引里的旧 golang1.27，golang/host 依旧缺失。
# 本脚本只负责“整仓替换目录”；重建索引由调用方 setup_feeds.sh 在其后统一执行。
#
# 可重复执行：已满足最低版本时直接跳过，不重复克隆。
#
# 用法：scripts/upgrade_golang_feed.sh <OpenWrt 源码目录>
#
# 可调环境变量：
#   GOLANG_FEED_REPO     Go 工具链 feed 仓库（默认 sbwml/packages_lang_golang）
#   GOLANG_FEED_BRANCH   仓库分支（默认 27.x，提供 Go 1.27.5）
#   GOLANG_MIN_VERSION   要求的最低 Go 版本（默认 1.27）
set -euo pipefail

SRC="${1:?用法: upgrade_golang_feed.sh <OpenWrt 源码目录>}"

GOLANG_FEED_REPO="${GOLANG_FEED_REPO:-https://github.com/sbwml/packages_lang_golang.git}"
GOLANG_FEED_BRANCH="${GOLANG_FEED_BRANCH:-27.x}"
GOLANG_MIN_VERSION="${GOLANG_MIN_VERSION:-1.27}"

LANG_DIR="feeds/packages/lang"
# 整仓落位目标：仓库根 == feeds/packages/lang/golang
GOLANG_DIR="$LANG_DIR/golang"

[[ -d "$SRC" ]] || { echo "源码目录不存在：$SRC"; exit 2; }
command -v git >/dev/null 2>&1 || { echo "未找到 git，无法替换 golang feed。"; exit 2; }

cd "$SRC"
[[ -d "$LANG_DIR" ]] || { echo "缺少 $LANG_DIR，请先完成 feeds 更新再升级 golang。"; exit 2; }

# 读取单包 golang 的版本：Makefile 在 <dir>/golang/Makefile（sbwml 单包布局）。
# 兼容旧的“Makefile 直接位于 <dir>/Makefile”布局。
read_go_version() {
  local dir="$1" mk major patch
  for mk in "$dir/golang/Makefile" "$dir/Makefile"; do
    [[ -f "$mk" ]] || continue
    major="$(sed -n 's/^GO_VERSION_MAJOR_MINOR:=\(.*\)$/\1/p' "$mk" | head -n1 | tr -d '[:space:]')"
    patch="$(sed -n 's/^GO_VERSION_PATCH:=\(.*\)$/\1/p' "$mk" | head -n1 | tr -d '[:space:]')"
    [[ -z "$major" ]] && return 0
    if [[ -n "$patch" && "$patch" != "0" ]]; then
      printf '%s.%s\n' "$major" "$patch"
    else
      printf '%s\n' "$major"
    fi
    return 0
  done
  return 0
}

# 按「主.次.补丁」逐段比较；$1 >= $2 返回 0。
ver_ge() {
  local a="$1" b="$2" ai bi i
  local -a A B
  IFS=. read -r -a A <<< "$a"
  IFS=. read -r -a B <<< "$b"
  for ((i=0; i<3; i++)); do
    ai="${A[i]:-0}"; bi="${B[i]:-0}"
    ((10#$ai > 10#$bi)) && return 0
    ((10#$ai < 10#$bi)) && return 1
  done
  return 0
}

# 校验某个目录是否为“整仓 sbwml 单包”布局：
#   golang/Makefile 必须 PKG_NAME:=golang（这样才提供 golang/host），
#   且 golang/Makefile 以 include ../golang-*.mk 引用的同级文件齐备。
validate_single_package_layout() {
  local dir="$1" mk
  mk="$dir/golang/Makefile"
  [[ -f "$mk" ]] || {
    echo "错误：缺少 $dir/golang/Makefile，分支结构不符合单包 feed 布局。"
    return 1
  }
  grep -q '^PKG_NAME:=golang[[:space:]]*$' "$mk" || {
    echo "错误：$mk 的 PKG_NAME 不是 golang，无法提供 golang/host。"
    return 1
  }
  grep -q 'include \.\./golang-package\.mk' "$mk" || {
    echo "错误：$mk 未以 include ../golang-package.mk 引用上级文件，分支结构异常。"
    return 1
  }
  local f
  for f in golang-package.mk golang-compiler.mk golang-values.mk golang-host-build.mk golang-build.sh; do
    [[ -e "$dir/$f" ]] || { echo "错误：缺少 $dir/$f，单包 feed 不完整。"; return 1; }
  done
  return 0
}

CURRENT="$(read_go_version "$GOLANG_DIR" || true)"
# 只有“整仓单包布局且版本达标”才算已升级，避免把官方多包目录误判成已完成。
if [[ -n "$CURRENT" ]] && validate_single_package_layout "$GOLANG_DIR" >/dev/null 2>&1 \
   && ver_ge "$CURRENT" "$GOLANG_MIN_VERSION"; then
  echo "Go 工具链已为单包 feed（$CURRENT >= $GOLANG_MIN_VERSION），跳过替换。"
  exit 0
fi

echo "== 升级 Go 工具链（当前 ${CURRENT:-未知/官方多包}，要求 >= $GOLANG_MIN_VERSION）=="
echo "  仓库：$GOLANG_FEED_REPO  分支：$GOLANG_FEED_BRANCH"

TMP="$(mktemp -d "$LANG_DIR/.golang-feed.XXXXXX")"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

if ! git clone --depth 1 --branch "$GOLANG_FEED_BRANCH" "$GOLANG_FEED_REPO" "$TMP/repo" >/dev/null 2>&1; then
  echo "错误：克隆 Go 工具链 feed 失败。"
  echo "  仓库：$GOLANG_FEED_REPO  分支：$GOLANG_FEED_BRANCH"
  echo "  请检查网络，或用 GOLANG_FEED_REPO / GOLANG_FEED_BRANCH 指定可访问的镜像与分支。"
  exit 1
fi

# 克隆下来的必须是整仓单包布局，且版本达标，否则不动现有目录（先验证后落地）。
validate_single_package_layout "$TMP/repo" || {
  echo "  该分支不能用于提供 golang/host，已中止且未改动现有 feed。"
  exit 1
}

NEW_VERSION="$(read_go_version "$TMP/repo" || true)"
if [[ -z "$NEW_VERSION" ]]; then
  echo "错误：无法从候选分支的 golang/Makefile 解析出 Go 版本，已中止且未改动现有 feed。"
  exit 1
fi
if ! ver_ge "$NEW_VERSION" "$GOLANG_MIN_VERSION"; then
  echo "错误：候选分支 Go 为 $NEW_VERSION，低于要求的 $GOLANG_MIN_VERSION。"
  echo "  请用 GOLANG_FEED_BRANCH 指定更高版本分支。已中止，现有 golang 目录保持不变。"
  exit 1
fi

# 全部校验通过，原子落位：整仓替换 feeds/packages/lang/golang（仓库根即单包 feed 目录）。
rm -rf "$GOLANG_DIR"
cp -a "$TMP/repo" "$GOLANG_DIR"
# 克隆带下来的 .git 在 OpenWrt feed 里无用且会干扰 scan，删除。
rm -rf "$GOLANG_DIR/.git"

# 清掉 feeds install 可能已按旧索引建立的 golang 版本化符号链接，
# 否则旧链接会和新包名混在一起。
rm -f package/feeds/packages/golang \
      package/feeds/packages/golang1.26 \
      package/feeds/packages/golang1.27 \
      package/feeds/packages/golang-bootstrap 2>/dev/null || true

# 落地后复核一次，确认最终目录确实可用。
INSTALLED="$(read_go_version "$GOLANG_DIR" || true)"
if [[ -z "$INSTALLED" ]]; then
  echo "错误：替换后未能从 $GOLANG_DIR/golang/Makefile 解析出 Go 版本。"
  exit 1
fi
validate_single_package_layout "$GOLANG_DIR" || exit 1
if ! ver_ge "$INSTALLED" "$GOLANG_MIN_VERSION"; then
  echo "错误：替换得到的 Go 为 $INSTALLED，仍低于要求的 $GOLANG_MIN_VERSION。"
  exit 1
fi

echo "Go 工具链已整仓替换为单包 feed（$INSTALLED，包名 golang，提供 golang/host）。"
echo "注意：调用方需随后执行 'scripts/feeds update -i packages' 重建索引，再 feeds install。"
