# shellcheck shell=sh
# shellcheck disable=SC3043 # `local` is supported by both busybox ash and mksh.
#
# On-device "quick update" of the tailscale binaries, sourced by tsctl.
#
# The normal update path is a new module release (built and checksummed by CI)
# installed through the root manager. This is the shortcut that swaps the
# binaries in place and restarts tailscaled without a reboot. It downloads the
# official static tarball from pkgs.tailscale.com, verifies the published
# SHA-256, keeps the previous binaries for rollback, and rolls back on its own
# when the new daemon does not come up.
#
# Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.

PKGS_BASE=${TSX_PKGS_BASE:-https://pkgs.tailscale.com}
UPDATE_CACHE=$RUN_DIR/update.json

# Maps the CPU to the architecture suffix used by Tailscale's tarballs.
ts_arch() {
  case $(uname -m) in
    aarch64 | arm64 | armv8*) echo arm64 ;;
    armv7* | armv6* | arm*) echo arm ;;
    x86_64 | amd64) echo amd64 ;;
    i?86 | x86) echo 386 ;;
    *) return 1 ;;
  esac
}

# dl URL OUT. Prefers curl, which verifies TLS certificates; busybox wget does
# not, in which case integrity rests on the published SHA-256 alone.
DL_TOOL=
DL_TLS=0
pick_downloader() {
  local c
  for c in curl /data/data/com.termux/files/usr/bin/curl; do
    if "$c" --version > /dev/null 2>&1; then
      DL_TOOL=$c DL_TLS=1
      return 0
    fi
  done
  if [ -n "$BB" ] && "$BB" wget --help > /dev/null 2>&1; then
    DL_TOOL="$BB wget" DL_TLS=0
    return 0
  fi
  if command -v wget > /dev/null 2>&1; then
    DL_TOOL=wget DL_TLS=0
    return 0
  fi
  return 1
}

dl() {
  [ -n "$DL_TOOL" ] || pick_downloader || { echo "no downloader (curl or busybox wget) found" >&2; return 1; }
  rm -f "$2"
  if [ "$DL_TLS" = 1 ]; then
    "$DL_TOOL" -fsSL --connect-timeout 15 --max-time 900 -o "$2" "$1" || return 1
  else
    # shellcheck disable=SC2086 # "$BB wget" is two words on purpose
    $DL_TOOL -q -T 30 --no-check-certificate -O "$2" "$1" || return 1
  fi
  [ -s "$2" ]
}

write_update_cache() { # current latest error
  local avail=false
  is_version "$1" && is_version "$2" && ver_gt "$2" "$1" && avail=true
  printf '{"current":%s,"latest":%s,"track":"%s","available":%s,"checkedAt":%s,"downloader":%s,"tlsVerified":%s,"error":%s}\n' \
    "$(json_str "$1")" "$(json_str "$2")" "$UPDATE_TRACK" "$avail" "$(now)" \
    "$(json_str "${DL_TOOL##*/}")" "$(json_bool "$DL_TLS")" "$(json_str "$3")" > "$UPDATE_CACHE"
}

# Prints the latest version on the configured track.
latest_version() {
  local f="$TMP_DIR/pkgs.json" v
  dl "$PKGS_BASE/$UPDATE_TRACK/?mode=json&os=linux" "$f" || return 1
  v=$(sed -n 's/.*"TarballsVersion"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$f" | head -n 1)
  rm -f "$f"
  is_version "$v" || return 1
  echo "$v"
}

update_check() {
  local json="$1" cur latest err=''
  config_load
  pick_downloader
  cur=$(ts_bin_version)
  latest=$(latest_version) || err="could not fetch $PKGS_BASE/$UPDATE_TRACK/ (network?)"
  write_update_cache "$cur" "$latest" "$err"
  if [ "$json" = 1 ]; then
    cat "$UPDATE_CACHE"
  elif [ -n "$err" ]; then
    echo "$err" >&2
    return 1
  elif ver_gt "$latest" "$cur"; then
    echo "update available: $cur -> $latest ($UPDATE_TRACK). Run: tsctl update apply"
  else
    echo "up to date: $cur ($UPDATE_TRACK latest is $latest)"
  fi
  [ -z "$err" ]
}

# Healthy = the daemon runs the expected version and answers on its socket.
daemon_healthy() { # expected_version
  local s v
  [ -n "$(tailscaled_pid)" ] || return 1
  s=$(ts_cli status --json 2> /dev/null) || return 1
  v=$(printf '%s\n' "$s" | sed -n 's/^	"Version": "\([^"]*\)".*/\1/p' | head -n 1)
  case $v in "$1" | "$1"-*) ;; *) return 1 ;; esac
  [ -n "$(printf '%s\n' "$s" | json_field BackendState)" ]
}

install_binaries() { # SRC_DIR - atomic per file; a running binary may be replaced
  local f
  for f in tailscale tailscaled; do
    cp -f "$1/$f" "$BIN_DIR/.$f.new" || return 1
    chmod 0755 "$BIN_DIR/.$f.new"
    chown 0:0 "$BIN_DIR/.$f.new" 2> /dev/null
    chcon u:object_r:system_file:s0 "$BIN_DIR/.$f.new" 2> /dev/null
  done
  mv -f "$BIN_DIR/.tailscale.new" "$TAILSCALE" && mv -f "$BIN_DIR/.tailscaled.new" "$TAILSCALED"
}

restart_if_running() {
  [ "$1" = 1 ] || return 0
  run_self restart > /dev/null 2>&1
}

wait_healthy() { # version seconds
  local i=0
  while [ $i -lt "$2" ]; do
    daemon_healthy "$1" && return 0
    sleep 2
    i=$((i + 2))
  done
  return 1
}

update_result() { # json ok message
  if [ "$1" = 1 ]; then
    printf '{"ok":%s,"message":%s,"version":%s}\n' "$2" "$(json_str "$3")" "$(json_str "$(ts_bin_version)")"
  elif [ "$2" = true ]; then
    echo "$3"
  else
    echo "update failed: $3" >&2
  fi
  [ "$2" = true ]
}

update_apply() { # [VERSION] json
  local want="$1" json="$2" arch cur work name tgz expect got src newv was_running=0
  config_load
  arch=$(ts_arch) || { update_result "$json" false "unsupported CPU $(uname -m)"; return 1; }
  cur=$(ts_bin_version)
  if [ -z "$want" ]; then
    want=$(latest_version) || { update_result "$json" false "could not fetch the latest version"; return 1; }
  fi
  is_version "$want" || { update_result "$json" false "bad version: $want"; return 1; }
  if [ "$want" = "$cur" ]; then
    update_result "$json" true "already on $cur"
    return 0
  fi

  pick_downloader
  work=$TMP_DIR/update.$$
  rm -rf "$work"
  mkdir -p "$work"
  name=tailscale_${want}_${arch}
  tgz=$work/$name.tgz
  log_info "update: $cur -> $want ($arch) via ${DL_TOOL##*/}, tls-verified=$DL_TLS"
  [ "$json" = 1 ] || echo "downloading $name.tgz ..."
  if ! dl "$PKGS_BASE/$UPDATE_TRACK/$name.tgz" "$tgz" || ! dl "$PKGS_BASE/$UPDATE_TRACK/$name.tgz.sha256" "$tgz.sha256"; then
    rm -rf "$work"
    update_result "$json" false "download failed"
    return 1
  fi
  expect=$(awk '{ print $1; exit }' "$tgz.sha256")
  got=$(sha256sum "$tgz" | awk '{ print $1 }')
  if ! printf '%s' "$expect" | grep -Eq '^[0-9a-f]{64}$' || [ "$expect" != "$got" ]; then
    log_err "update: checksum mismatch (expected $expect, got $got)"
    rm -rf "$work"
    update_result "$json" false "checksum mismatch"
    return 1
  fi
  if ! tar -xzf "$tgz" -C "$work"; then
    rm -rf "$work"
    update_result "$json" false "could not unpack the archive"
    return 1
  fi
  src=$work/$name
  if [ ! -f "$src/tailscale" ] || [ ! -f "$src/tailscaled" ]; then
    rm -rf "$work"
    update_result "$json" false "archive does not contain tailscale and tailscaled"
    return 1
  fi
  chmod 0755 "$src/tailscale" "$src/tailscaled"
  # Running the new CLI proves it executes on this CPU before anything changes.
  newv=$(timeout 10 "$src/tailscale" version 2> /dev/null | head -n 1)
  if [ "$newv" != "$want" ]; then
    rm -rf "$work"
    update_result "$json" false "new binary reports version '${newv:-none}', expected $want"
    return 1
  fi

  rm -rf "${BACKUP_DIR:?}/bin"
  mkdir -p "$BACKUP_DIR/bin"
  cp -p "$TAILSCALE" "$TAILSCALED" "$BACKUP_DIR/bin/" && echo "$cur" > "$BACKUP_DIR/bin/VERSION"

  [ -n "$(supervisor_pid)" ] && was_running=1
  if ! install_binaries "$src"; then
    rm -rf "$work"
    install_binaries "$BACKUP_DIR/bin"
    update_result "$json" false "could not install the new binaries"
    return 1
  fi
  rm -rf "$work"
  restart_if_running $was_running

  if [ $was_running = 1 ] && ! wait_healthy "$want" "${TSX_HEALTH_TIMEOUT:-60}"; then
    log_err "update: $want did not become healthy, rolling back to $cur"
    install_binaries "$BACKUP_DIR/bin"
    restart_if_running 1
    write_update_cache "$(ts_bin_version)" "$want" "update to $want failed health check; rolled back"
    update_result "$json" false "tailscaled $want did not start correctly; rolled back to $cur"
    return 1
  fi
  log_info "update: now on $want"
  write_update_cache "$want" "$want" ""
  update_description
  update_result "$json" true "updated $cur -> $want"
}

cmd_update() {
  local sub="${1:-check}" json=0 ver='' a
  [ $# -gt 0 ] && shift
  for a in "$@"; do
    case $a in
      --json) json=1 ;;
      *) ver=$a ;;
    esac
  done
  case $sub in
    check) update_check $json ;;
    apply) update_apply "$ver" $json ;;
    *) echo "usage: tsctl update check|apply [VERSION] [--json]" >&2; return 2 ;;
  esac
}

cmd_rollback() {
  local json=0 bk cur was_running=0
  [ "$1" = --json ] && json=1
  config_load
  bk=$(cat "$BACKUP_DIR/bin/VERSION" 2> /dev/null)
  if [ ! -f "$BACKUP_DIR/bin/tailscaled" ] || [ -z "$bk" ]; then
    update_result "$json" false "no backup to roll back to"
    return 1
  fi
  cur=$(ts_bin_version)
  [ -n "$(supervisor_pid)" ] && was_running=1
  install_binaries "$BACKUP_DIR/bin" || { update_result "$json" false "could not restore binaries"; return 1; }
  log_info "rollback: $cur -> $bk"
  rm -rf "${BACKUP_DIR:?}/bin"
  restart_if_running $was_running
  rm -f "$UPDATE_CACHE"
  update_description
  update_result "$json" true "rolled back $cur -> $bk"
}
