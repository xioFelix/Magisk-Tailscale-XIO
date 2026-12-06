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

PKGS_BASE=https://pkgs.tailscale.com
# The Linux harness serves local HTTPS fixtures. Android always uses the
# official package endpoint, regardless of the calling app's environment.
if ! is_android; then
  PKGS_BASE=${TSX_PKGS_BASE:-$PKGS_BASE}
fi
UPDATE_CACHE=$RUN_DIR/update.json

# Match the ABI selected during installation, including 32-bit Android
# userspace on a 64-bit kernel. Older installations have no ARCH file.
ts_arch() {
  local abi
  abi=$(cat "$BIN_DIR/ARCH" 2> /dev/null)
  if [ -z "$abi" ] && is_android; then
    abi=$(/system/bin/getprop ro.product.cpu.abi)
  fi
  case ${abi:-$(uname -m)} in
    arm64 | arm64-v8a | aarch64) echo arm64 ;;
    arm | armeabi* | armv[5-8]*) echo arm ;;
    x64 | x86_64 | amd64) echo amd64 ;;
    i?86 | x86) echo 386 ;;
    *) return 1 ;;
  esac
}

DL_TOOL=
DL_TLS=0
pick_downloader() {
  if is_android; then
    [ -x /system/bin/curl ] || return 1
    DL_TOOL=/system/bin/curl
  else
    [ -x /usr/bin/curl ] || return 1
    DL_TOOL=/usr/bin/curl
  fi
  DL_TLS=1
}

dl() {
  case $1 in https://*) ;; *) return 1 ;; esac
  set -- -q --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL \
    --connect-timeout 15 --max-time 900 -o "$2" "$1"
  if is_android; then
    # Keep the platform CA store and ignore user curlrc, proxy and CA settings.
    env -i PATH=/system/bin "$DL_TOOL" "$@"
  else
    "$DL_TOOL" "$@"
  fi
}

write_update_cache() { # current latest error
  local avail=false json
  is_version "$1" && is_version "$2" && ver_gt "$2" "$1" && avail=true
  json=$(printf '{"current":%s,"latest":%s,"track":"%s","available":%s,"checkedAt":%s,"downloader":%s,"tlsVerified":%s,"error":%s}' \
    "$(json_str "$1")" "$(json_str "$2")" "$UPDATE_TRACK" "$avail" "$(now)" \
    "$(json_str "${DL_TOOL##*/}")" "$(json_bool "$DL_TLS")" "$(json_str "$3")")
  write_atomic "$UPDATE_CACHE" "$json"
}

# Prints the latest version on the configured track.
latest_version() {
  local f v
  f=$(mktemp "$TMP_DIR/pkgs.XXXXXX") || return 1
  if dl "$PKGS_BASE/$UPDATE_TRACK/?mode=json&os=linux" "$f"; then
    v=$(sed -n 's/.*"TarballsVersion"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$f" | head -n 1)
  fi
  rm -f "$f"
  is_version "$v" || return 1
  echo "$v"
}

update_check() {
  local json="$1" cur latest err=''
  config_load
  cur=$(ts_bin_version)
  if ! pick_downloader; then
    err="trusted system curl is unavailable; install the Release ZIP through your root manager"
  elif ! latest=$(latest_version); then
    err="could not fetch the release list over verified HTTPS"
    DL_TLS=0
  fi
  write_update_cache "$cur" "$latest" "$err" || return 1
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

daemon_healthy() { # expected_version previous_mode
  local s v state
  [ -n "$(tailscaled_pid)" ] || return 1
  s=$(ts_cli status --json 2> /dev/null) || return 1
  v=$(printf '%s\n' "$s" | json_field Version)
  case $v in "$1" | "$1"-*) ;; *) return 1 ;; esac
  state=$(printf '%s\n' "$s" | json_field BackendState)
  case $state in
    Running) return 0 ;;
    NeedsLogin | NeedsMachineAuth | Stopped) [ "$2" = daemon ] ;;
    *) return 1 ;;
  esac
}

install_binaries() { # SRC_DIR - atomic per file; a running binary may be replaced
  local f
  for f in tailscale tailscaled; do
    cp -f "$1/$f" "$BIN_DIR/.$f.new" && chmod 0755 "$BIN_DIR/.$f.new" || return 1
    chown 0:0 "$BIN_DIR/.$f.new" 2> /dev/null
    chcon u:object_r:system_file:s0 "$BIN_DIR/.$f.new" 2> /dev/null
  done
  rm -f "$RUN_DIR/ts_version"
  mv -f "$BIN_DIR/.tailscale.new" "$TAILSCALE" && mv -f "$BIN_DIR/.tailscaled.new" "$TAILSCALED"
}

running_mode() {
  if [ -z "$(supervisor_pid)" ] && ! has_tailscaled; then
    echo stopped
  elif is_backend_running; then
    echo online
  else
    echo daemon
  fi
}

start_and_check() { # expected_version previous_mode
  local deadline
  [ "$(ts_bin_version)" = "$1" ] || return 1
  if [ "$2" = stopped ]; then
    [ "$(timeout 10 "$TAILSCALED" --version 2> /dev/null | head -n 1)" = "$1" ]
    return
  fi
  cmd_start > /dev/null 2>&1 || return 1
  deadline=$(($(now) + ${TSX_HEALTH_TIMEOUT:-60}))
  while [ "$(now)" -lt "$deadline" ]; do
    daemon_healthy "$1" "$2" && return 0
    sleep 2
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

# Keep the previous backup current until the new one is complete. Promotion is
# one rename of a tiny pointer file. A stopped service is left stopped.
save_backup() { # version
  local dir
  dir=$(mktemp -d "$BACKUP_DIR/bin.XXXXXX") || return 1
  if copy_checked "$TAILSCALE" "$dir/tailscale" && copy_checked "$TAILSCALED" "$dir/tailscaled" &&
    write_atomic "$dir/VERSION" "$1"; then
    printf '%s\n' "$dir"
    return 0
  fi
  rm -rf "$dir"
  return 1
}

select_backup() {
  local name=none
  [ -z "$1" ] || name=${1##*/}
  write_atomic "$BACKUP_DIR/current" "$name"
}

discard_generated_backup() {
  case $1 in "$BACKUP_DIR"/bin.??????) rm -rf "$1" ;; esac
}

save_update_state() {
  if [ -e "$STATE_FILE" ]; then
    copy_checked "$STATE_FILE" "$1/tailscaled.state"
  else
    touch "$1/state-absent"
  fi
}

restore_update_state() {
  if [ -f "$1/state-absent" ]; then
    rm -f "$STATE_FILE"
  else
    copy_checked "$1/tailscaled.state" "$STATE_FILE"
  fi
}

restore_backup() { # backup version mode restore_state
  cmd_stop > /dev/null && install_binaries "$1" || return 1
  if [ "$4" = state ]; then
    restore_update_state "$1" || return 1
  fi
  start_and_check "$2" "$3" && rm -f "$UPDATE_PENDING"
}

update_apply() ( # [VERSION] json
  local want="$1" json="$2" arch cur work name tgz expect got src mode backup previous
  [ ! -f "$UPDATE_PENDING" ] || { update_result "$json" false "restore the interrupted update with tsctl rollback first"; return 1; }
  if migration_pending || module_inactive; then
    update_result "$json" false "enable XIO and finish the staged migration before updating"
    return 1
  fi
  config_load
  arch=$(ts_arch) || { update_result "$json" false "unsupported installed architecture"; return 1; }
  cur=$(ts_bin_version)
  is_version "$cur" || { update_result "$json" false "could not read the installed version"; return 1; }
  pick_downloader || { update_result "$json" false "trusted system curl is unavailable; use the Release ZIP"; return 1; }
  if [ -z "$want" ]; then
    want=$(latest_version) || { update_result "$json" false "could not fetch the latest version over verified HTTPS"; return 1; }
  fi
  is_version "$want" || { update_result "$json" false "bad version: $want"; return 1; }
  if [ "$want" = "$cur" ]; then
    update_result "$json" true "already on $cur"
    return
  fi

  work=$(mktemp -d "$TMP_DIR/update.XXXXXX") ||
    { update_result "$json" false "could not stage the download"; return 1; }
  trap 'rm -rf "$work"' EXIT
  name=tailscale_${want}_${arch}
  tgz=$work/$name.tgz
  log_info "update: $cur -> $want ($arch) over verified HTTPS"
  [ "$json" = 1 ] || echo "downloading $name.tgz ..."
  if ! dl "$PKGS_BASE/$UPDATE_TRACK/$name.tgz" "$tgz" || ! dl "$PKGS_BASE/$UPDATE_TRACK/$name.tgz.sha256" "$tgz.sha256"; then
    update_result "$json" false "download over verified HTTPS failed"
    return 1
  fi
  expect=$(awk '{ print $1; exit }' "$tgz.sha256")
  got=$(sha256sum "$tgz" | awk '{ print $1 }')
  if ! printf '%s' "$expect" | grep -Eq '^[0-9a-f]{64}$' || [ "$expect" != "$got" ]; then
    log_err "update: checksum mismatch"
    update_result "$json" false "checksum mismatch"
    return 1
  fi
  src=$work/$name
  if ! tar -xzf "$tgz" -C "$work" "$name/tailscale" "$name/tailscaled" ||
    [ ! -f "$src/tailscale" ] || [ -L "$src/tailscale" ] || [ ! -f "$src/tailscaled" ] || [ -L "$src/tailscaled" ]; then
    update_result "$json" false "archive does not contain both regular binary files"
    return 1
  fi
  if ! chmod 0755 "$src/tailscale" "$src/tailscaled" ||
    [ "$(timeout 10 "$src/tailscale" version 2> /dev/null | head -n 1)" != "$want" ] ||
    [ "$(timeout 10 "$src/tailscaled" --version 2> /dev/null | head -n 1)" != "$want" ]; then
    update_result "$json" false "new binaries do not report the expected version $want"
    return 1
  fi

  previous=$(active_backup) || previous=
  backup=$(save_backup "$cur") || { update_result "$json" false "could not back up the installed binaries"; return 1; }
  mode=$(running_mode)
  if ! cmd_stop > /dev/null; then
    discard_generated_backup "$backup"
    update_result "$json" false "could not stop the existing daemon"
    return 1
  fi
  if ! save_update_state "$backup" || ! select_backup "$backup" ||
    ! write_atomic "$UPDATE_PENDING" "$mode state"; then
    if select_backup "$previous"; then discard_generated_backup "$backup"; fi
    if ! start_and_check "$cur" "$mode"; then
      update_result "$json" false "could not record the backup and the old daemon did not recover"
      return 1
    fi
    update_result "$json" false "could not record a complete backup; the installed version is unchanged"
    return 1
  fi

  if install_binaries "$src" && start_and_check "$want" "$mode" && rm -f "$UPDATE_PENDING"; then
    discard_generated_backup "$previous"
    write_update_cache "$want" "$want" ""
    log_info "update: now on $want"
    update_description
    update_result "$json" true "updated $cur -> $want"
    return
  fi

  log_err "update: $want did not become healthy, restoring $cur"
  if restore_backup "$backup" "$cur" "$mode" state; then
    if select_backup "$previous"; then discard_generated_backup "$backup"; fi
    write_update_cache "$cur" "$want" "update to $want failed; restored and verified $cur"
    update_result "$json" false "update to $want failed; restored and verified $cur"
  else
    write_update_cache "$(ts_bin_version)" "$want" "update and recovery failed; run tsctl rollback"
    update_result "$json" false "update and recovery failed; the backup is retained. Run tsctl rollback"
  fi
)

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
    apply) with_operation_lock update_apply "$ver" "$json" ;;
    *) echo "usage: tsctl update check|apply [VERSION] [--json]" >&2; return 2 ;;
  esac
}

cmd_rollback() {
  local json=0 bk cur mode dir restore=binaries
  [ "$1" = --json ] && json=1
  config_load
  dir=$(active_backup)
  if [ -z "$dir" ] || [ ! -s "$dir/tailscale" ] || [ ! -s "$dir/tailscaled" ]; then
    update_result "$json" false "no backup to roll back to"
    return 1
  fi
  bk=$(cat "$dir/VERSION")
  is_version "$bk" || { update_result "$json" false "invalid backup version"; return 1; }
  cur=$(ts_bin_version)
  if [ -f "$UPDATE_PENDING" ]; then
    read -r mode restore < "$UPDATE_PENDING"
    case "$mode:$restore" in
      stopped:state | online:state | daemon:state | stopped:binaries | online:binaries | daemon:binaries) ;;
      *) update_result "$json" false "invalid recovery information"; return 1 ;;
    esac
  else
    mode=$(running_mode)
    write_atomic "$UPDATE_PENDING" "$mode $restore" ||
      { update_result "$json" false "could not record the rollback"; return 1; }
  fi
  if ! restore_backup "$dir" "$bk" "$mode" "$restore"; then
    update_result "$json" false "rollback did not become healthy; backup retained"
    return 1
  fi
  if select_backup ""; then discard_generated_backup "$dir"; fi
  log_info "rollback: $cur -> $bk"
  rm -f "$UPDATE_CACHE"
  update_description
  update_result "$json" true "restored and verified $bk"
}
