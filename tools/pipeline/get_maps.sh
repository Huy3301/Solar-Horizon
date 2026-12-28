#!/usr/bin/env bash
# Downloads the public maps listed in sources.txt. usage: get_maps.sh <dir>
set -euo pipefail
LIST=$(cd "$(dirname "$0")" && pwd)/sources.txt
mkdir -p "$1"; cd "$1"
while read -r name url; do
	case "$name" in ''|'#'*) continue ;; esac
	[ -s "$name" ] && continue
	mkdir -p "$(dirname "$name")"; echo "$name"
	curl -fsSL --retry 4 --retry-delay 3 -o "$name.part" "$url" && mv "$name.part" "$name"
done < "$LIST"
