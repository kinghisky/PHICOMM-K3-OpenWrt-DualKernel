#!/usr/bin/env bash
#
# 安装 OpenWrt 构建依赖。
# 本地运行（普通用户）会按需使用 sudo；GitHub Actions 中脚本以 root 运行，不再叠加 sudo。
set -euo pipefail

SUDO=""
if [[ "$(id -u)" -ne 0 ]]; then
  SUDO="sudo"
fi
export DEBIAN_FRONTEND=noninteractive

echo "== 更新软件源 =="
$SUDO apt-get update -o Acquire::Retries=3

BASE_PKGS=(
  build-essential clang flex bison g++ gawk gcc-multilib g++-multilib
  gettext git libncurses-dev libssl-dev python3 python3-dev python3-setuptools
  rsync unzip zlib1g-dev file wget curl time perl subversion swig libelf-dev
  bc cpio
)

echo "== 安装基础依赖 =="
if ! $SUDO apt-get install -y "${BASE_PKGS[@]}"; then
  echo "批量安装未完全成功，改为逐个安装并跳过当前系统不可用的包。"
  for pkg in "${BASE_PKGS[@]}"; do
    $SUDO apt-get install -y "$pkg" || echo "跳过不可用包：$pkg"
  done
fi

# 以下包名在部分 Ubuntu 版本已被移除或改名，缺失通常不影响 bcm53xx 构建。
OPTIONAL_PKGS=(ecj fastjar java-propose-classpath python3-distutils)
for pkg in "${OPTIONAL_PKGS[@]}"; do
  $SUDO apt-get install -y "$pkg" >/dev/null 2>&1 \
    || echo "提示：可选包 $pkg 在当前系统不可用，已跳过。"
done

echo "== 依赖安装完成 =="
