#!/usr/bin/env bash
set -euo pipefail
. /etc/os-release
echo "${PRETTY_NAME:-unknown}"; uname -m; free -h; df -h .
for x in git make gcc g++ python3 rsync; do command -v "$x" >/dev/null || { echo "Missing $x"; exit 1; }; done
[[ "${VERSION_ID:-}" == "24.04" ]] || echo "Warning: intended host is Ubuntu 24.04"
