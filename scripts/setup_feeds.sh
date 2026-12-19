#!/usr/bin/env bash
#
# 准备 feed：按需追加第三方 feed、更新、清理与代理 feed 重名的旧包、安装。
# 可重复执行：重复运行时不会重复追加 feeds.conf.default，也不会累积冲突包。
#
# 用法：ENABLE_PROXY_FEEDS=1 scripts/setup_feeds.sh <OpenWrt 源码目录>
set -euo pipefail

SRC="${1:?用法: setup_feeds.sh <OpenWrt 源码目录>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

[[ -d "$SRC" ]] || { echo "源码目录不存在：$SRC"; exit 2; }
cd "$SRC"
[[ -f feeds.conf.default ]] || { echo "缺少 feeds.conf.default：$SRC"; exit 2; }

ADDONS="$ROOT/feeds.conf.addons"

THIRD_PARTY_FEEDS=(passwall_packages passwall_luci openclash)
# 这些包同时存在于 OpenWrt 官方 feeds/packages 与 passwall feed，
# 保留官方旧版会与 passwall 自带的新版冲突并可能选错版本，故先移除。
PROXY_CONFLICTS="xray-core v2ray-geodata v2ray-plugin xray-plugin sing-box chinadns-ng \
dns2socks hysteria ipt2socks microsocks naiveproxy shadowsocks-rust shadowsocksr-libev \
simple-obfs tcping geoview shadow-tls smartdns"

ENABLE_PROXY_FEEDS="${ENABLE_PROXY_FEEDS:-0}"

# 与 OpenWrt scripts/feeds 的配置行正则保持一致：
#   ^src-([\w\-]+)((?:\s+--\w+(?:=\S+)?)*)\s+(\w+)(?:\s+(\S.*))?$
feed_line_ok() {
  printf '%s\n' "$1" | grep -Eq \
    '^src-[A-Za-z0-9_-]+([[:space:]]+--[A-Za-z0-9_]+(=[^[:space:]]+)?)*[[:space:]]+[A-Za-z0-9_]+([[:space:]]+[^[:space:]].*)?$'
}

# 加固 feeds.conf.default：
#   1) 去掉行尾 CR（URL 尾部带 \r 会让 git clone 失败）；
#   2) 删除「单独一个 #」的注释行。OpenWrt 用 s/#.+$// 去注释，该式要求 # 后至少
#      还有一个字符，裸 # 不生效，会被当作非法内容报 "Syntax error ... line N"。
sanitize_feeds_conf() {
  local before after
  before="$(sha256sum feeds.conf.default | awk '{print $1}')"
  sed -i -e 's/\r$//' -e '/^[[:space:]]*#[[:space:]]*$/d' feeds.conf.default
  after="$(sha256sum feeds.conf.default | awk '{print $1}')"
  if [[ "$before" != "$after" ]]; then
    echo "  已修正 feeds.conf.default 中的行尾 CR 或非法空注释行。"
  fi
}

# 用与 OpenWrt 相同的规则做解析自检，避免再次抛出难以定位的 Syntax error。
verify_feeds_conf() {
  local file="$1"
  if command -v perl >/dev/null 2>&1; then
    if ! perl - "$file" <<'PERL'
use strict;
use warnings;
my $f = shift @ARGV;
open(my $fh, '<', $f) or die "无法读取 $f\n";
my $line = 0;
my %seen;
while (<$fh>) {
    chomp;
    s/#.+$//;
    $line++;
    next unless /\S/;
    my ($type, $flags, $name, $urls) =
        m!^src-([\w\-]+)((?:\s+--\w+(?:=\S+)?)*)\s+(\w+)(?:\s+(\S.*))?$!;
    die "  第 $line 行不符合 OpenWrt feed 语法。\n" unless ($type && $name);
    die "  第 $line 行 feed 名重复：$name\n" if $seen{$name}++;
}
PERL
    then
      echo "错误：feeds.conf.default 解析自检未通过，已中止，避免 feeds 阶段再报难以定位的错误。"
      return 1
    fi
    echo "feeds.conf.default 解析自检通过。"
  else
    local bad
    bad="$(sed -e 's/#.\{1,\}//' "$file" \
      | grep -nE '[^[:space:]]' \
      | grep -vE '^[0-9]+:src-[A-Za-z0-9_-]+([[:space:]]+--[A-Za-z0-9_]+(=[^[:space:]]+)?)*[[:space:]]+[A-Za-z0-9_]+([[:space:]]+[^[:space:]].*)?$' \
      || true)"
    if [[ -n "$bad" ]]; then
      echo "feeds.conf.default 解析自检失败，以下行不符合 OpenWrt feed 语法："
      echo "$bad"
      exit 1
    fi
    echo "feeds.conf.default 解析自检通过。"
  fi
}

if [[ "$ENABLE_PROXY_FEEDS" == "1" ]]; then
  # 拦住已失效的旧地址。只检查 src- 配置行，注释里提到旧域名不算。
  if grep -Eq '^[[:space:]]*src-.*xiaorouji' "$ADDONS"; then
    echo "错误：feeds.conf.addons 仍含已失效的 xiaorouji 地址。"
    echo "passwall 上游已迁至 https://github.com/Openwrt-Passwall ，请改用新地址。"
    exit 1
  fi

  echo "== 准备 feeds.conf.default =="
  sanitize_feeds_conf

  # 先全部校验，再一次性写入：任何一项不合格都不会留下半写状态。
  pending=()
  for name in "${THIRD_PARTY_FEEDS[@]}"; do
    cnt="$(awk -v n="$name" '$1 ~ /^src-/ && $2 == n' "$ADDONS" | wc -l)"
    if [[ "$cnt" -eq 0 ]]; then
      echo "错误：feeds.conf.addons 缺少 feed 定义：$name"
      exit 1
    fi
    if [[ "$cnt" -gt 1 ]]; then
      echo "错误：feeds.conf.addons 中 feed $name 定义了 $cnt 次，请只保留一行。"
      exit 1
    fi
    line="$(awk -v n="$name" '$1 ~ /^src-/ && $2 == n { print; exit }' "$ADDONS")"
    feed_line_ok "$line" || {
      echo "错误：feeds.conf.addons 中 $name 的行不符合 OpenWrt feed 语法："
      echo "  $line"
      exit 1
    }
    if grep -Eq "^[[:space:]]*src-[^[:space:]]+[[:space:]]+${name}([[:space:]]|\$)" feeds.conf.default; then
      echo "  feed 已存在，跳过：$name"
    else
      echo "  待追加 feed：$name"
      pending+=("$line")
    fi
  done

  if [[ ${#pending[@]} -gt 0 ]]; then
    printf '%s\n' "${pending[@]}" >> feeds.conf.default
  fi
  echo "  本次新增 ${#pending[@]} 条 feed。"

  verify_feeds_conf feeds.conf.default || exit 2
fi

echo "== 更新 feed =="
./scripts/feeds update -a || echo "警告：feeds update -a 未完全成功，继续按 feed 逐个核对。"

if [[ "$ENABLE_PROXY_FEEDS" == "1" ]]; then
  ./scripts/feeds update "${THIRD_PARTY_FEEDS[@]}" \
    || { echo "第三方 feed 更新失败，请检查网络与 feeds.conf.addons 中的地址、分支。"; exit 1; }
  for f in "${THIRD_PARTY_FEEDS[@]}"; do
    [[ -d "feeds/$f" ]] \
      || { echo "第三方 feed 拉取失败：feeds/$f（请检查 feeds.conf.addons 的地址与分支）"; exit 1; }
  done

  echo "== 清理与代理 feed 重名的官方旧包 =="
  for c in $PROXY_CONFLICTS; do
    rm -rf "feeds/packages/net/$c" "package/feeds/packages/$c"
  done

  # 第三方滚动 feed 的 Go 程序（如 v2ray-plugin）要求比稳定版自带更新的 Go，
  # 而 OpenWrt 固定 GOTOOLCHAIN=local，不会自动下载；更关键的是 v25.12.6 的官方
  # golang 已重构成版本化多包（只提供 golang1.27/host，不再提供裸名 golang/host），
  # 而 passwall 等仍依赖 golang/host，故用 sbwml 单包 feed 整仓替换官方 golang 目录。
  echo "== 升级 golang feed 以满足第三方包要求 =="
  "$ROOT/scripts/upgrade_golang_feed.sh" "$SRC"

  # feeds install 只按既有索引建链接、不会重扫目录；上面是在首次 update 建索引之后
  # 才替换的 golang 目录，因此必须重建 packages 索引（-i 只扫描重建，不做 git pull，
  # 不会把刚替换的 golang 目录再覆盖回官方版本），否则 install -a 仍装旧的 golang1.27，
  # defconfig 时会因 golang/host 缺失生成损坏的 .config-package.in。
  echo "== 重建 packages feed 索引（使新 golang/host 生效）=="
  if ! ./scripts/feeds update -i packages; then
    echo "错误：packages feed 索引重建失败，无法保证 golang/host 可用。"
    exit 1
  fi
  # 再次确保第三方 feed 目录仍在（update -i packages 只动 packages，不影响它们）。
  for f in "${THIRD_PARTY_FEEDS[@]}"; do
    [[ -d "feeds/$f" ]] || { echo "第三方 feed 目录丢失：feeds/$f"; exit 1; }
  done
fi

for f in packages luci; do
  [[ -d "feeds/$f" ]] || { echo "基础 feed 缺失：feeds/$f"; exit 1; }
done

echo "== 安装 feed =="
./scripts/feeds install -a

echo "feed 准备完成。"
