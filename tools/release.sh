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
is_ver() { [[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

latest_tailscale() {
  local v
  v=$(curl -fsSL --retry 3 "$PKGS/stable/?mode=json&os=linux" | jq -r '.TarballsVersion // empty') || true
  if ! is_ver "$v"; then
    # Fallback: the newest GitHub release tag of tailscale/tailscale.
    v=$(curl -fsSL --retry 3 https://api.github.com/repos/tailscale/tailscale/releases/latest | jq -r '.tag_name // empty' | sed 's/^v//') || true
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
    if [[ $prev_version =~ ^v([0-9]+\.[0-9]+\.[0-9]+)-r([0-9]+)$ ]]; then
      prev_ts=${BASH_REMATCH[1]}
      prev_rev=${BASH_REMATCH[2]}
    fi
  fi

  if [ "$target" != "$prev_ts" ]; then
    rev=1 release=true
  elif [ "$force" = true ]; then
    rev=$((prev_rev + 1)) release=true
  else
    rev=$prev_rev release=false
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

cmd_finalize() {
  local version="$1" code="$2" ts="$3" zip_url="$4" date tmp
  [[ $version =~ ^v[0-9.]+-r[0-9]+$ ]] || die "bad version '$version'"
  [[ $code =~ ^[0-9]+$ ]] || die "bad versionCode '$code'"
  is_ver "$ts" || die "bad Tailscale version '$ts'"
  date=$(date -u +%Y-%m-%d)

  jq -n --arg v "$version" --argjson c "$code" --arg z "$zip_url" \
    --arg cl "https://raw.githubusercontent.com/$REPO/$BRANCH/CHANGELOG.md" \
    '{version: $v, versionCode: $c, zipUrl: $z, changelog: $cl}' > "$UPDATE_JSON"

  [ -f "$CHANGELOG" ] || printf '# Changelog\n' > "$CHANGELOG"
  grep -q "^## $version " "$CHANGELOG" && return 0
  tmp=$(mktemp)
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
  ' "$CHANGELOG" > "$tmp"
  mv "$tmp" "$CHANGELOG"
}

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
