#!/usr/bin/env bash
# WebUI X can cache a URL across modules and across upgrades of the same module.
# Keep the source tree directly previewable, but ship content-specific URLs.
set -euo pipefail
src=$(cd "$(dirname "${BASH_SOURCE[0]}")/../module/webroot" && pwd)
dest=${1:?expected output directory}
mkdir -p "$dest"
html=$(cat "$src/index.html")
for ext in css js; do
  name=tailscale-xio.$ext
  digest=$(sha256sum < "$src/$name")
  asset=tailscale-xio.${digest:0:16}.$ext
  [[ $html == *"=\"$name\""* ]] || { echo "Missing reference to $name" >&2; exit 1; }
  cp "$src/$name" "$dest/$asset"
  html=${html//$name/$asset}
done
printf '%s\n' "$html" > "$dest/index.html"
