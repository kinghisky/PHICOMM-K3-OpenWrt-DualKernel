#!/usr/bin/env bash
set -euo pipefail
DIR="${1:?Usage: $0 output/stable}"
[[ -d "$DIR" ]] || exit 2
[[ -f "$DIR/SHA256SUMS" ]] && (cd "$DIR" && sha256sum -c SHA256SUMS)
find "$DIR" -maxdepth 1 -type f -printf '%f %s bytes\n' | sort
echo "Checksum success does not prove device compatibility. Inspect image metadata and recovery path."
