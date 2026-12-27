#!/usr/bin/env bash
# Release bookkeeping for CI.
#
#   tools/release.sh plan
#       Decides whether to release and with which version. Reads update.json
#       and the latest Tailscale stable version. Env: FORCE=true|false,
#       PIN=<x.y.z> (optional). Writes key=value lines to $GITHUB_OUTPUT (or
#       stdout).
#   tools/release.sh finalize VERSION VERSION_CODE TS_VERSION ZIP_URL
#       Writes update.json and adds the CHANGELOG.md entry.
#   tools/release.sh notes VERSION
#       Prints the CHANGELOG.md section for VERSION (release notes).
#
# Version scheme: v<tailscale version>-r<module revision>, e.g. v1.106.4-r1.
# A new Tailscale version resets the revision to 1; a forced (module-only)
# release bumps it. versionCode is YYYYMMDDNN (UTC date + daily counter), so
# it always increases, whatever the upstream version numbers do.
#
# Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
UPDATE_JSON=$ROOT/update.json
CHANGELOG=$ROOT/CHANGELOG.md
PKGS=${PKGS_BASE:-https://pkgs.tailscale.com}
REPO=${GITHUB_REPOSITORY:-xioFelix/Magisk-Tailscale-XIO}
BRANCH=${RELEASE_BRANCH:-main}

die() { echo "release: $*" >&2; exit 1; }
out() { if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >> "$GITHUB_OUTPUT"; fi; echo "$1"; }
is_ver() { [[ $1 =~ ^[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}$ ]]; }

older_than() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    split(a, left, "[.]"); split(b, right, "[.]")
    for (i=1; i<=3; i++) {
      if (left[i]+0 < right[i]+0) exit 0
      if (left[i]+0 > right[i]+0) exit 1
    }
    exit 1
  }'
}

latest_tailscale() {
  local v
  local args=(-q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 45 --retry 3)
  v=$(curl "${args[@]}" "$PKGS/stable/?mode=json&os=linux" | jq -r '.TarballsVersion // empty') || true
  if ! is_ver "$v"; then
    # Fallback: the newest GitHub release tag of tailscale/tailscale.
    v=$(curl "${args[@]}" https://api.github.com/repos/tailscale/tailscale/releases/latest | jq -r '.tag_name // empty' | sed 's/^v//') || true
  fi
  is_ver "$v" || die "could not determine the latest Tailscale version"
  echo "$v"
}

cmd_plan() {
  local force="${FORCE:-false}" pin="${PIN:-}" target prev_version=none prev_code=0 prev_ts='' prev_rev=0 rev release today base code
  if [ -n "$pin" ]; then
    is_ver "$pin" || die "PIN must look like 1.106.4, got '$pin'"
    target=$pin
  else
    target=$(latest_tailscale)
  fi
  if [ -f "$UPDATE_JSON" ]; then
    prev_version=$(jq -r '.version // "none"' "$UPDATE_JSON")
    prev_code=$(jq -r '.versionCode // 0 | tonumber' "$UPDATE_JSON")
    [[ $prev_code =~ ^[0-9]{1,10}$ && $prev_code -lt 2147483647 ]] || die "invalid or exhausted versionCode"
    if [[ $prev_version =~ ^v([0-9]+\.[0-9]+\.[0-9]+)-r([1-9][0-9]{0,8})$ ]]; then
      prev_ts=${BASH_REMATCH[1]}
      prev_rev=${BASH_REMATCH[2]}
    elif [ "$prev_version" != none ]; then
      die "unrecognized previous version in update.json"
    fi
  fi

  # A lagging metadata server must not trigger a downgrade. Explicit pins
  # still work, but must not reuse a tag from an older release.
  if [[ -z $pin && -n $prev_ts ]] && older_than "$target" "$prev_ts"; then
    echo "release: ignoring stale stable metadata ($target), keeping $prev_ts" >&2
    target=$prev_ts
  fi
  if [ "$target" != "$prev_ts" ]; then
    rev=1 release=true
  elif [ "$force" = true ]; then
    rev=$((prev_rev + 1)) release=true
  else
    rev=$prev_rev release=false
  fi
  if [[ $release == true && -f $CHANGELOG ]]; then
    rev=$(awk -v prefix="v$target-r" -v next_rev="$rev" '
      $1 == "##" && index($2, prefix) == 1 {
        r=substr($2,length(prefix)+1)
        if (r ~ /^[0-9]+$/ && r+0 >= next_rev) next_rev=r+1
      }
      END {print next_rev}
    ' "$CHANGELOG")
  fi

  today=$(date -u +%Y%m%d)
  base=$((today * 100))
  if [ "$prev_code" -gt "$base" ] && [ "$prev_code" -lt $((base + 99)) ]; then
    code=$((prev_code + 1))
  else
    code=$((base + 1))
  fi
  [ "$code" -gt "$prev_code" ] || code=$((prev_code + 1))

  out "release=$release"
  out "ts_version=$target"
  out "version=v$target-r$rev"
  out "version_code=$code"
  out "previous=$prev_version"
}

cmd_finalize() (
  local version="$1" code="$2" ts="$3" zip_url="$4" date stage previous
  [[ $version =~ ^v([0-9]+\.[0-9]+\.[0-9]+)-r[1-9][0-9]*$ && ${BASH_REMATCH[1]} == "$ts" ]] ||
    die "module version '$version' does not match Tailscale '$ts'"
  [[ $code =~ ^[1-9][0-9]{0,9}$ && $code -le 2147483647 ]] || die "bad versionCode '$code'"
  [[ $zip_url =~ ^https://[^[:space:]]+$ ]] || die "expected an HTTPS zip URL"
  is_ver "$ts" || die "bad Tailscale version '$ts'"
  date=$(date -u +%Y-%m-%d)
  stage=$(mktemp -d "$ROOT/.release.XXXXXX")
  trap 'rm -rf "$stage"' EXIT

  jq -n --arg v "$version" --argjson c "$code" --arg z "$zip_url" \
    --arg cl "https://raw.githubusercontent.com/$REPO/$BRANCH/CHANGELOG.md" \
    '{version: $v, versionCode: $c, zipUrl: $z, changelog: $cl}' > "$stage/update.json"
  if [[ -f $UPDATE_JSON ]]; then
    previous=$(jq -r '.versionCode // 0 | tonumber' "$UPDATE_JSON")
    if ! cmp -s "$stage/update.json" "$UPDATE_JSON" && [ "$previous" -ge "$code" ]; then
      die "versionCode must increase"
    fi
  fi

  if [ -f "$CHANGELOG" ]; then cp "$CHANGELOG" "$stage/source"; else printf '# Changelog\n' > "$stage/source"; fi
  if awk -v v="$version" '$1=="##" && $2==v { found=1 } END { exit !found }' "$stage/source"; then
    mv -f "$stage/update.json" "$UPDATE_JSON"
    return 0
  fi
  # Notes collected under "## Unreleased" become this release's section (with
  # the Tailscale version on top) and an empty "## Unreleased" stays in place.
  awk -v head="## $version ($date)" -v ts="- Tailscale $ts ([release notes](https://tailscale.com/changelog))" '
    function emit(s) { print s; last = s }
    function release_head() { emit("## Unreleased"); emit(""); emit(head); emit(""); emit(ts) }
    !inserted && /^## Unreleased/ { release_head(); inserted = 1; skip = 1; next }
    !inserted && /^## / { release_head(); emit(""); inserted = 1 }
    skip && /^[[:space:]]*$/ { skip = 0; next }
    { skip = 0; if (/^## / && last != "") emit(""); emit($0) }
    END { if (!inserted) { if (last != "") emit(""); release_head() } }
  ' "$stage/source" > "$stage/CHANGELOG.md"
  mv -f "$stage/CHANGELOG.md" "$CHANGELOG"
  mv -f "$stage/update.json" "$UPDATE_JSON"
)

cmd_notes() {
  local version="$1"
  awk -v v="## $version " '
    index($0, v) == 1 { on = 1; next }
    on && /^## / { exit }
    on { print }
  ' "$CHANGELOG"
  printf '\n---\nInstall the zip with Magisk, KernelSU or APatch, then reboot. Installed copies update through the root manager.\n'
  printf 'Unofficial module, not affiliated with Tailscale Inc. Tailscale binaries: official static builds from pkgs.tailscale.com, SHA-256 verified at build time.\n'
}

case ${1:-} in
  plan) cmd_plan ;;
  finalize) shift; [ $# -eq 4 ] || die "usage: finalize VERSION VERSION_CODE TS_VERSION ZIP_URL"; cmd_finalize "$@" ;;
  notes) shift; [ $# -eq 1 ] || die "usage: notes VERSION"; cmd_notes "$1" ;;
  *) die "usage: release.sh plan|finalize|notes" ;;
esac
