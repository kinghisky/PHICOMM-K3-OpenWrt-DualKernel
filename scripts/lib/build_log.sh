#!/usr/bin/env bash
#
# 构建日志工具，被 build_stable.sh / build_experimental.sh 以 source 方式引入。
#
# 背景：OpenWrt 的 include/verbose.mk 只有在详细度包含 's'（即 make V=s 或 V=99）
# 时才打印完整编译命令，其它情况走“安静档”，只打印消息行。一次完整构建用 V=s
# 会产生数十 MB 日志，GitHub Actions 对超大步骤日志会截断并另给下载入口，
# 结果出错时反而在界面上看不到真正的报错。
#
# 做法：命令的完整输出原样写入日志文件；界面 stdout 只保留“短行”，
# 跳过超长编译命令行，并在末尾提示被省略的行数。

: "${OPENWRT_UI_LOG_LINE_MAX:=1200}"

# run_logged <日志文件> <命令...>
#   完整输出追加到日志文件；界面只输出长度不超过阈值的行。
#   返回被包装命令自身的退出码（不受 tee / awk 影响）。
run_logged() {
  local log="$1"; shift
  mkdir -p "$(dirname "$log")"
  # 记录调用方的 errexit 状态，退出时原样恢复，不改变调用方行为。
  local rc had_e=0
  case "$-" in *e*) had_e=1 ;; esac
  set +e
  "$@" 2>&1 | tee -a "$log" | awk -v max="$OPENWRT_UI_LOG_LINE_MAX" '
    length($0) <= max { print; fflush(); next }
    { dropped++ }
    END {
      if (dropped > 0)
        printf "[界面已省略 %d 行超长编译命令，完整内容见日志文件]\n", dropped
    }
  '
  rc="${PIPESTATUS[0]}"
  [[ "$had_e" == 1 ]] && set -e || set +e
  return "$rc"
}

# log_tail <日志文件> [行数]
#   打印日志末尾的短行（跳过超长编译命令），用于失败后在界面直接看到报错。
log_tail() {
  local log="$1" n="${2:-40}"
  [[ -f "$log" ]] || return 0
  tail -n 2000 "$log" \
    | awk -v max="$OPENWRT_UI_LOG_LINE_MAX" 'length($0) <= max' \
    | tail -n "$n"
}
