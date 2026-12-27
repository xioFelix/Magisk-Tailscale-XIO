#!/usr/bin/env bash
# Builds the Tailscale XIO module zip from module/ and the official Tailscale
# static binaries (https://pkgs.tailscale.com/stable/#static).
#
#   tools/build.sh [--ts-version 1.106.4] [--version v1.106.4-r1]
#                  [--version-code 2026120601] [--arch arm64[,arm,x64,x86]]
#                  [--tarball-dir DIR] [--cache-dir DIR] [--out dist]
#                  [--update-json URL]
#
# Every downloaded tarball is checked against the .sha256 published next to
# it. --tarball-dir expects local tarballs and their .sha256 files. For a
# fully offline build supply tailscale_VERSION.LICENSE too, unless the
# archive already contains LICENSE. --cache-dir
# keeps tarballs between CI runs: what is already there is reused, only the
# missing ones are downloaded.
#
# Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PKGS=${PKGS_BASE:-https://pkgs.tailscale.com}
TRACK=${TRACK:-stable}
REPO=${GITHUB_REPOSITORY:-xioFelix/Magisk-Tailscale-XIO}

TS_VERSION=
VERSION=
VERSION_CODE=
ARCHES=arm64
OUT=$ROOT/dist
TARBALL_DIR=
CACHE_DIR=
UPDATE_JSON=${UPDATE_JSON_URL:-https://raw.githubusercontent.com/$REPO/main/update.json}
DESCRIPTION="Tailscale for rooted Android, tracking official releases. Unofficial, not affiliated with Tailscale Inc."

die() { echo "build: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case $1 in
    --ts-version) TS_VERSION=$2; shift 2 ;;
    --version) VERSION=$2; shift 2 ;;
    --version-code) VERSION_CODE=$2; shift 2 ;;
    --arch) ARCHES=$2; shift 2 ;;
    --tarball-dir) TARBALL_DIR=$(cd "$2" && pwd); shift 2 ;;
    --cache-dir) mkdir -p "$2"; CACHE_DIR=$(cd "$2" && pwd); shift 2 ;;
    --out) OUT=$2; shift 2 ;;
    --update-json) UPDATE_JSON=$2; shift 2 ;;
    -h | --help) sed -n '2,16p' "$0"; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

fetch() {
  local url=$1 output=$2
  local args=(-q -fsSL --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 15 --speed-limit 1024 --speed-time 25 -o "$output")
  curl "${args[@]}" "$url" && return 0
  [[ $url == https://pkgs.tailscale.com/* ]] || return 1
  echo "Primary download failed. Trying dl.tailscale.com" >&2
  curl "${args[@]}" "https://dl.tailscale.com/${url#https://pkgs.tailscale.com/}"
}

WORK=$(mktemp -d)
OUTPUT_STAGE=
trap 'rm -rf "$WORK"; if [[ -n $OUTPUT_STAGE ]]; then rm -rf "$OUTPUT_STAGE"; fi' EXIT
[[ $ARCHES =~ ^(arm64|arm|x64|x86)(,(arm64|arm|x64|x86))*$ ]] || die "use --arch arm64[,arm,x64,x86]"
case $TRACK in stable | unstable) ;; *) die "bad track: '$TRACK'" ;; esac
if [ -z "$TS_VERSION" ]; then
  fetch "$PKGS/$TRACK/?mode=json&os=linux" "$WORK/release.json"
  TS_VERSION=$(jq -r .TarballsVersion "$WORK/release.json")
fi
[[ $TS_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "bad Tailscale version: '$TS_VERSION'"
: "${VERSION:=v$TS_VERSION-dev}"
: "${VERSION_CODE:=$(date -u +%Y%m%d)00}"
[[ $VERSION =~ ^v[0-9A-Za-z.+-]+$ ]] || die "bad module version: '$VERSION'"
if [[ ! $VERSION_CODE =~ ^[1-9][0-9]{0,9}$ ]] || [ "$VERSION_CODE" -gt 2147483647 ]; then
  die "bad versionCode: '$VERSION_CODE'"
fi
[[ $UPDATE_JSON =~ ^https://[^[:space:]|]+$ && $UPDATE_JSON != *\\* ]] || die "bad update JSON URL"

# Magisk's $ARCH names -> Tailscale tarball suffixes.
ts_arch() {
  case $1 in
    arm64) echo arm64 ;;
    arm) echo arm ;;
    x64) echo amd64 ;;
    x86) echo 386 ;;
    *) die "unknown arch '$1' (use arm64, arm, x64, x86)" ;;
  esac
}

STAGE=$WORK/stage
mkdir -p "$STAGE" "$OUT"
OUT=$(cd "$OUT" && pwd)

echo "==> Tailscale XIO $VERSION ($VERSION_CODE), Tailscale $TS_VERSION, arch: $ARCHES"
# Package only runtime files. Local logs, editor backups and device state
# must never end up in a published module, even in a dirty checkout.
for f in META-INF/com/google/android/{update-binary,updater-script} action.sh customize.sh service.sh uninstall.sh \
  defaults/settings.conf scripts/{common.sh,migration.sh,update.sh,tsctl} system/bin/{tailscale,tsctl}; do
  mkdir -p "$STAGE/$(dirname "$f")"
  cp "$ROOT/module/$f" "$STAGE/$f"
done
bash "$ROOT/tools/build-webui.sh" "$STAGE/webroot"
escaped_url=$(printf '%s' "$UPDATE_JSON" | sed 's/&/\\\&/g')
sed -e "s|@VERSION@|$VERSION|" -e "s|@VERSION_CODE@|$VERSION_CODE|" \
  -e "s|@DESCRIPTION@|$DESCRIPTION|" -e "s|@UPDATE_JSON@|$escaped_url|" \
  "$ROOT/module/module.prop.in" > "$STAGE/module.prop"
printf '%s\n' "$DESCRIPTION" > "$STAGE/description.txt"

IFS=, read -r -a arch_list <<< "$ARCHES"
for a in "${arch_list[@]}"; do
  [ ! -d "$STAGE/bin/$a" ] || die "duplicate arch '$a'"
  t=$(ts_arch "$a")
  name=tailscale_${TS_VERSION}_$t
  tgz=$WORK/$name.tgz
  cache_download=0
  if [ -n "$TARBALL_DIR" ]; then
    cp "$TARBALL_DIR/$name.tgz" "$tgz" || die "missing $TARBALL_DIR/$name.tgz"
    cp "$TARBALL_DIR/$name.tgz.sha256" "$tgz.sha256" || die "missing checksum for $name.tgz"
  elif [ -n "$CACHE_DIR" ] && [ -f "$CACHE_DIR/$name.tgz" ] && [ -f "$CACHE_DIR/$name.tgz.sha256" ]; then
    echo "--> cached $name.tgz"
    cp "$CACHE_DIR/$name.tgz" "$tgz"
    cp "$CACHE_DIR/$name.tgz.sha256" "$tgz.sha256"
  else
    echo "--> downloading $name.tgz"
    fetch "$PKGS/$TRACK/$name.tgz" "$tgz" || die "download failed: $PKGS/$TRACK/$name.tgz"
    fetch "$PKGS/$TRACK/$name.tgz.sha256" "$tgz.sha256" || die "checksum download failed"
    cache_download=1
  fi
  want=$(awk '{ print $1; exit }' "$tgz.sha256")
  got=$(sha256sum "$tgz" | awk '{ print $1 }')
  [ "$want" = "$got" ] || die "checksum mismatch for $name.tgz (want $want, got $got)"
  if [ "$cache_download" = 1 ] && [ -n "$CACHE_DIR" ]; then
    cp "$tgz" "$CACHE_DIR/$name.tgz"
    cp "$tgz.sha256" "$CACHE_DIR/$name.tgz.sha256"
  fi
  echo "    sha256 ok: $got"
  tar -xzf "$tgz" -C "$WORK" "$name/tailscale" "$name/tailscaled"
  if [ "$a" = "${arch_list[0]}" ]; then
    tar -xzf "$tgz" -C "$WORK" "$name/LICENSE" 2>/dev/null || true
  fi
  mkdir -p "$STAGE/bin/$a"
  for b in tailscale tailscaled; do
    [[ -f "$WORK/$name/$b" && -s "$WORK/$name/$b" && ! -L "$WORK/$name/$b" ]] || die "$name.tgz has no regular $b"
    install -m 0755 "$WORK/$name/$b" "$STAGE/bin/$a/$b"
  done
  if command -v file > /dev/null; then
    echo "    $(file -b "$STAGE/bin/$a/tailscaled" | cut -c1-90)"
  fi
done

# Licenses: this module's, and Tailscale's for the bundled binaries.
mkdir -p "$STAGE/licenses"
cp "$ROOT/LICENSE" "$STAGE/LICENSE"
license_file="$WORK/tailscale_${TS_VERSION}_$(ts_arch "${arch_list[0]}")/LICENSE"
license_name="tailscale_$TS_VERSION.LICENSE"
license_dest="$STAGE/licenses/tailscale-LICENSE"
if [[ -s "$license_file" && ! -L "$license_file" ]]; then
  cp "$license_file" "$license_dest"
elif [[ -n $TARBALL_DIR && -s "$TARBALL_DIR/$license_name" ]]; then
  cp "$TARBALL_DIR/$license_name" "$license_dest"
elif [[ -n $CACHE_DIR && -s "$CACHE_DIR/$license_name" ]]; then
  cp "$CACHE_DIR/$license_name" "$license_dest"
else
  fetch "https://raw.githubusercontent.com/tailscale/tailscale/v$TS_VERSION/LICENSE" "$license_dest" ||
    die "could not fetch Tailscale's LICENSE; provide $license_name next to the tarballs"
  if [ -n "$CACHE_DIR" ]; then cp "$license_dest" "$CACHE_DIR/$license_name"; fi
fi
[ -s "$license_dest" ] || die "empty Tailscale LICENSE"

# Sanity checks: LF line endings in every text file, required files present.
if grep -rIl $'\r' "$STAGE" --exclude-dir=bin > /dev/null 2>&1; then
  die "CRLF line endings found: $(grep -rIl $'\r' "$STAGE" --exclude-dir=bin | tr '\n' ' ')"
fi
for f in module.prop customize.sh service.sh action.sh uninstall.sh scripts/tsctl scripts/common.sh \
  scripts/update.sh scripts/migration.sh webroot/index.html META-INF/com/google/android/update-binary; do
  [ -f "$STAGE/$f" ] || die "missing $f"
done

# Reproducible archive: fixed timestamps, sorted entries, no extra attributes.
export COPYFILE_DISABLE=1
EPOCH=${SOURCE_DATE_EPOCH:-$(git -C "$ROOT" log -1 --format=%ct 2> /dev/null || date +%s)}
find "$STAGE" -type d -exec chmod 0755 {} +
find "$STAGE" -type f -exec chmod 0644 {} +
find "$STAGE/bin" "$STAGE/scripts" "$STAGE/system/bin" -type f -exec chmod 0755 {} +
chmod 0755 "$STAGE"/*.sh "$STAGE/META-INF/com/google/android/update-binary"
TOUCH_DATE=$(date -u -d "@$EPOCH" +%Y%m%d%H%M.%S 2> /dev/null ||
  date -u -r "$EPOCH" +%Y%m%d%H%M.%S)
TZ=UTC find "$STAGE" -exec touch -h -t "$TOUCH_DATE" {} +

ZIP_NAME=tailscale_xio-$VERSION.zip
OUTPUT_STAGE=$(mktemp -d "$OUT/.tsx.XXXXXX")
(cd "$STAGE" && find . -type f | LC_ALL=C sort | sed 's|^\./||' | TZ=UTC zip -q -X -9 -@ "$OUTPUT_STAGE/$ZIP_NAME")
(cd "$OUTPUT_STAGE" && unzip -tq "$ZIP_NAME" >/dev/null && sha256sum "$ZIP_NAME" > "$ZIP_NAME.sha256")
mv -f "$OUTPUT_STAGE/$ZIP_NAME" "$OUTPUT_STAGE/$ZIP_NAME.sha256" "$OUT/"

echo "==> $OUT/$ZIP_NAME ($(du -h "$OUT/$ZIP_NAME" | cut -f1))"
cat "$OUT/$ZIP_NAME.sha256"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "zip=$OUT/$ZIP_NAME"
    echo "zip_name=$ZIP_NAME"
  } >> "$GITHUB_OUTPUT"
fi
