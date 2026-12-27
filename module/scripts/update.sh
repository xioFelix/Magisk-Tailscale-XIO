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
PKGS_ALT=https://dl.tailscale.com
# The Linux harness serves local HTTPS fixtures. Android always uses the
# official package endpoint, regardless of the calling app's environment.
if ! is_android && [ -n "$TSX_PKGS_BASE" ]; then
  PKGS_BASE=$TSX_PKGS_BASE
  PKGS_ALT=${TSX_PKGS_ALT:-}
fi
UPDATE_CACHE=$RUN_DIR/update.json
DL_TRIES=${TSX_DL_TRIES:-3}
DL_ERR=
UPDATE_TRANSFER=$RUN_DIR/update.transfer
INVALID_PROXY_MSG="invalid saved update proxy; correct or clear UPDATE_PROXY before downloading"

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

# One curl run. stderr goes to a file so that a failure can be explained in the
# log and in the WebUI instead of a generic "download failed".
dl_once() { # URL OUT TIMEOUT [RESUME] [PROBE]
  local url="$1" out="$2" limit="$3" resume="$4" probe="$5"
  set -- "$DL_TOOL" -q --proto '=https' --proto-redir '=https' --tlsv1.2 \
    -fsSL --connect-timeout 15 --max-time "$limit" -o "$out"
  if [ "$probe" = 1 ]; then
    set -- "$@" --write-out '%{http_code} %{http_connect} %{time_total}'
  fi
  [ -z "$UPDATE_PROXY" ] || set -- "$@" --proxy "$UPDATE_PROXY" --noproxy ""
  [ -z "$resume" ] || set -- "$@" -C -
  case $out in *.tgz) set -- "$@" --speed-limit 1024 --speed-time 25 -D "$out.headers" ;; esac
  if is_android; then
    # Keep the platform CA store and ignore user curlrc, proxy and CA settings.
    set -- env -i PATH=/system/bin "$@"
  fi
  "$@" "$url" 2> "$out.err"
}

# Restrict resumption to the archive. Metadata requests must fit within the
# WebUI bridge timeout (three 15-second attempts and two short waits).
dl() { # URL OUT SOURCE TRIES [HAS_NEXT]
  local url="$1" out="$2" n=1 rc limit=15 resume archive=0 detail
  local source="$3" tries="$4" next="$5" http
  DL_ERR=
  case $url in https://*) ;; *) DL_ERR='only HTTPS downloads are allowed'; return 1 ;; esac
  case $out in *.tgz) archive=1 limit=900 ;; esac
  while :; do
    resume=
    if [ "$archive" = 1 ]; then
      [ "$n" -gt 1 ] && [ -s "$out" ] && resume=1
      rm -f "$out.headers"
      if [ "$UPDATE_WORKER" = 1 ]; then
        write_atomic "$UPDATE_TRANSFER" "$n $tries $source $out"
      fi
    fi
    dl_once "$url" "$out" "$limit" "$resume"
    rc=$?
    [ "$rc" -eq 0 ] && return 0
    detail=$(single_line "$(cat "$out.err" 2> /dev/null)")
    detail=${detail#"curl: ($rc) "}
    # User-defined endpoints may contain private hostnames or paths.
    if [ -n "$UPDATE_PROXY" ] || [ "${source#mirror}" != "$source" ]; then
      http=$(printf '%s' "$detail" | sed -n 's/.*returned error: \([0-9][0-9][0-9]\).*/ HTTP \1/p')
      detail="$source${http}${UPDATE_PROXY:+ via proxy}"
    fi
    DL_ERR="curl $rc: ${detail:-download failed}"
    # The server cannot resume or the range is no longer satisfiable.
    case $rc in
      33 | 36) rm -f "$out" ;;
      22) if [ -n "$resume" ] && grep -q '^HTTP/[^ ]* 416' "$out.headers"; then rm -f "$out"; fi ;;
    esac
    # Move straight to the next source on connection failure. Give a
    # partially transferred archive one chance to resume on this host.
    if [ -n "$next" ] && { [ ! -s "$out" ] || [ "$n" -ge 2 ]; }; then break; fi
    [ "$n" -lt "$tries" ] || break
    log_warn "update: $source attempt $n/$tries failed: $DL_ERR"
    n=$((n + 1))
    sleep 2
  done
  return 1
}

# A captive portal or a stale CDN error page can return HTTP 200. Treat it
# like a failed request so the other official source still gets a chance.
metadata_dl() { # BASE RELATIVE_PATH OUT SOURCE TRIES
  dl "$1/$2" "$3" "$4" "$5" || return 1
  case $2 in
    *.sha256)
      awk 'NR==1 { ok=(length($1)==64 && $1 ~ /^[0-9a-f]+$/) } END {exit !ok}' "$3" && return 0
      DL_ERR="invalid official checksum" ;;
    *)
      is_version "$(release_version "$3")" && return 0
      DL_ERR="invalid release list" ;;
  esac
  return 1
}

# Only these two hosts may provide the release list and trust digest. The
# primary gets one attempt before failover; keep checks within the bridge budget.
official_dl() { # RELATIVE_PATH OUT
  local path="$1" out="$2"
  if [ -z "$PKGS_ALT" ] || [ "$DL_TRIES" -le 1 ]; then
    metadata_dl "$PKGS_BASE" "$path" "$out" primary "$DL_TRIES"
    return
  fi
  metadata_dl "$PKGS_BASE" "$path" "$out" primary 1 && return 0
  log_warn "update: primary metadata request failed ($DL_ERR), trying alternate"
  metadata_dl "$PKGS_ALT" "$path" "$out" alternate "$((DL_TRIES - 1))"
}

# Each mirror gets a fresh file. Never append bytes from a different source,
# and never take a digest from a configurable mirror.
fetch_archive() { # NAME OUT VERSION EXPECTED_SHA256
  local name="$1" out="$2" ver="$3" expect="$4" got
  local root="$PKGS_BASE" rest="$UPDATE_MIRRORS" source=primary index=0
  while :; do
    rm -f "$out" "$out.headers" || { DL_ERR="cannot clear partial archive"; return 1; }
    [ "$UPDATE_WORKER" != 1 ] || rm -f "$UPDATE_TRANSFER"
    update_progress download "$ver"
    if dl "$root/$UPDATE_TRACK/$name.tgz" "$out" "$source" "$DL_TRIES" "$rest"; then
      update_progress verify "$ver"
      got=$(sha256sum "$out" | awk '{ print $1 }')
      if [ "$expect" = "$got" ]; then
        log_info "update: verified archive from $source"
        return 0
      fi
      DL_ERR="checksum mismatch"
    else
      DL_ERR="download failed: $DL_ERR"
    fi
    [ -n "$rest" ] || return 1
    root=${rest%%,*}
    if [ "$root" = "$rest" ]; then rest=; else rest=${rest#*,}; fi
    root=${root%/}
    index=$((index + 1))
    log_warn "update: $source failed ($DL_ERR), trying fallback $index"
    source=mirror$index
    if [ "$root" = https://dl.tailscale.com ]; then
      # Local fixture mode must never contact a live package server.
      [ -n "$PKGS_ALT" ] || return 1
      root=$PKGS_ALT
      source=alternate
    fi
  done
}

# Read on demand, without an extra HEAD request or a background sampling loop.
# Redirects and proxy handshakes have their own headers. A resumed 206 carries
# only the remaining Content-Length, so use the full size from Content-Range.
download_json() {
  local attempt tries source file bytes total
  if [ ! -s "$UPDATE_TRANSFER" ] || ! read -r attempt tries source file < "$UPDATE_TRANSFER"; then
    printf null
    return
  fi
  bytes=$(stat -c %s "$file" 2> /dev/null) || bytes=0
  total=$(awk '
    /^HTTP\// { status=$2; size=""; next }
    { sub(/\r$/, "") }
    status == 200 && tolower($1) == "content-length:" { size=$2 }
    status == 206 && tolower($1) == "content-range:" { split($NF, parts, "/"); size=parts[2] }
    END { if (size ~ /^[0-9]+$/ && size > 0) printf "%.0f", size }
  ' "$file.headers" 2> /dev/null)
  printf '{"bytes":%s,"total":%s,"attempt":%s,"tries":%s,"source":%s}' \
    "$(json_num "$bytes")" "$(json_num "$total")" "$(json_num "$attempt")" "$(json_num "$tries")" "$(json_str "$source")"
}

write_update_cache() { # current latest error
  local avail=false json
  is_version "$1" && is_version "$2" && ver_gt "$2" "$1" && avail=true
  json=$(printf '{"current":%s,"latest":%s,"track":"%s","available":%s,"checkedAt":%s,"downloader":%s,"tlsVerified":%s,"error":%s}' \
    "$(json_str "$1")" "$(json_str "$2")" "$UPDATE_TRACK" "$avail" "$(now)" \
    "$(json_str "${DL_TOOL##*/}")" "$(json_bool "$DL_TLS")" "$(json_str "$3")")
  write_atomic "$UPDATE_CACHE" "$json"
}

# ---------------------------------------------------------------------------
# Progress and the detached worker
# ---------------------------------------------------------------------------
# The WebUI used to call `update apply` and wait for it. That call has to
# survive a 40 MB download and a daemon restart, and it does not: the manager
# app freezes or kills the child process with its own cgroup, and the bridge
# gives up long before the download is done. The work therefore runs in a
# detached worker and the page polls `update status`.

UPDATE_SINCE=
# Only the detached worker publishes progress: a quick update started from a
# terminal prints to the terminal, and must not leave a state file behind that
# `update status` would later report as an interrupted run.
UPDATE_WORKER=0

update_progress() { # PHASE [VERSION]
  [ "$UPDATE_WORKER" = 1 ] || return 0
  local finished=null
  [ -n "$UPDATE_SINCE" ] || UPDATE_SINCE=$(now)
  case $1 in done | failed) finished=$(now) ;; esac
  write_atomic "$UPDATE_STATE" "$(printf '{"phase":"%s","version":%s,"since":%s,"pid":%s,"finished":%s}' \
    "$1" "$(json_str "${2:-}")" "$UPDATE_SINCE" "$$" "$finished")"
}

# What the WebUI polls: is the worker alive, what is it doing, and how did the
# last run end.
update_status_json() {
  local phase='' ver='' since='' elapsed=null result=null running=false transfer=null state finished=''
  update_running && running=true
  state=$(cat "$UPDATE_STATE" 2> /dev/null)
  if [ -n "$state" ]; then
    phase=$(printf '%s' "$state" | sed -n 's/.*"phase":"\([a-z]*\)".*/\1/p')
    ver=$(printf '%s' "$state" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')
    since=$(printf '%s' "$state" | sed -n 's/.*"since":\([0-9][0-9]*\).*/\1/p')
    finished=$(printf '%s' "$state" | sed -n 's/.*"finished":\([0-9][0-9]*\).*/\1/p')
  fi
  if [ "$running" = true ] && [ "$phase" = download ]; then transfer=$(download_json); fi
  [ ! -s "$UPDATE_RESULT" ] || result=$(json_or_null "$(cat "$UPDATE_RESULT")")
  # A phase left behind by a worker that is gone means the update was cut off.
  if [ "$running" = false ] && [ -n "$phase" ]; then
    case $phase in done | failed | interrupted) ;; *) phase=interrupted ;; esac
  fi
  since=$(json_num "$since")
  finished=$(json_num "$finished")
  if [ "$since" != null ]; then
    if [ "$finished" != null ]; then
      elapsed=$((finished - since))
    elif [ "$running" = true ]; then
      elapsed=$(($(now) - since))
    fi
    [ "$elapsed" = null ] || [ "$elapsed" -ge 0 ] || elapsed=0
  fi
  printf '{"running":%s,"phase":"%s","version":%s,"since":%s,"elapsed":%s,"download":%s,"result":%s}\n' \
    "$running" "$phase" "$(json_str "$ver")" "$since" "$elapsed" "$transfer" "$result"
}

# Starts `tsctl __update-worker TASK VERSION` outside this process and returns
# immediately, so that a caller in the WebUI is never the one holding the
# download open.
update_start_worker() { # TASK [VERSION]
  local task="$1" ver="${2:-}"
  # Reserve the status files before spawning. The worker inherits this lock
  # across setsid, including the gap before it can publish its pid.
  ensure_dirs || die "could not prepare the module data directory"
  exec 7>> "$RUN_DIR/update.lock" || die "could not open update lock"
  if ! flock -n 7 || update_running; then
    update_result 1 false "an update is already running"
    return 1
  fi
  if [ "$task" = apply ] && [ -f "$UPDATE_PENDING" ]; then
    update_result 1 false "restore the interrupted update with tsctl rollback first"
    return 1
  fi
  rm -f "$UPDATE_TRANSFER" "$UPDATE_STATE" "$UPDATE_RESULT" "$UPDATE_RESULT.tmp" "$UPDATE_RESULT.err" "$UPDATE_PID"
  # A process started from a WebUI or manager app inherits the app's cgroup and
  # would be frozen or killed together with the app.
  escape_cgroup
  set_oom_adj $$ -800
  # shellcheck disable=SC2046 # self_shell prints "busybox sh" or a single path
  spawn_detached $(self_shell) "$SELF" __update-worker "$task" "$ver"
  log_info "update: $task $ver started in a detached worker"
  printf '{"ok":true,"started":true,"message":%s}\n' "$(json_str "started $task $ver")"
}

# The worker itself. Everything it prints goes to files, because it has no
# terminal: stdout is the JSON result the WebUI reads, stderr is the reason.
cmd_update_worker() { # TASK [VERSION]
  local task="$1" ver="${2:-}" out="$UPDATE_RESULT.tmp" err="$UPDATE_RESULT.err" ok=0
  ensure_dirs || exit 1
  echo $$ > "$UPDATE_PID"
  trap 'rm -f "$UPDATE_TRANSFER" "$UPDATE_PID"; flock -u 7; config_load; update_description' EXIT
  rm -f "$out" "$err" "$UPDATE_RESULT"
  UPDATE_SINCE=$(now)
  UPDATE_WORKER=1
  update_progress start "$ver"
  log_info "update: worker $$ runs $task ${ver:-(latest)}"
  case $task in
    apply) with_operation_lock update_apply "$ver" 1 > "$out" 2> "$err" && ok=1 ;;
    rollback) with_operation_lock cmd_rollback --json > "$out" 2> "$err" && ok=1 ;;
    *) echo "tsctl: unknown update task: $task" >&2; exit 2 ;;
  esac
  if ! is_json_object "$out"; then
    local detail
    detail=$(single_line "$(cat "$err" 2> /dev/null)")
    update_result 1 false "${detail:-worker exited without a result}" > "$out"
    ok=0
  fi
  if ! mv -f "$out" "$UPDATE_RESULT"; then
    log_err "update: cannot record the worker result"
    update_progress failed "$ver"
    return 1
  fi
  if [ -z "$ver" ] && [ "$ok" = 1 ]; then
    ver=$(ts_bin_version)
  fi
  if [ "$ok" = 1 ]; then
    update_progress "done" "$ver"
  else
    update_progress failed "$ver"
  fi
  log_info "update: worker $$ finished $task ${ver:-(latest)} ok=$ok"
}

release_version() {
  sed -n 's/.*"TarballsVersion"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$1" | head -n 1
}

# Keep DL_ERR in the caller so metadata failures retain the curl diagnostic.
latest_version() {
  local f v=''
  LATEST_VERSION=
  f=$(mktemp "$TMP_DIR/pkgs.XXXXXX") || { DL_ERR="cannot create release list file"; return 1; }
  if official_dl "$UPDATE_TRACK/?mode=json&os=linux" "$f"; then
    v=$(release_version "$f")
  fi
  rm -f "$f" "$f.err"
  is_version "$v" || { DL_ERR=${DL_ERR:-invalid release list}; return 1; }
  LATEST_VERSION=$v
}

# Exercise exactly the path used by update check. Only fixed official URLs
# are contacted. No config/cache writes and no endpoint or raw stderr in JSON.
proxy_probe() (
  local proxy="$1" file stats rc http connect seconds ms reason host source=primary version
  config_load
  [ -n "$proxy" ] || proxy=$UPDATE_PROXY
  if ! valid_update_endpoint "$proxy" proxy; then
    echo '{"ok":false,"reason":"invalid"}'
    return 1
  fi
  UPDATE_PROXY=$proxy
  pick_downloader || { echo '{"ok":false,"reason":"unavailable"}'; return 1; }
  file=$(mktemp "$TMP_DIR/check.XXXXXX") || { echo '{"ok":false,"reason":"storage"}'; return 1; }
  trap 'rm -f "$file" "$file.err"' EXIT
  for host in "$PKGS_BASE" "$PKGS_ALT"; do
    [ -n "$host" ] || break
    [ "$host" = "$PKGS_BASE" ] || source=alternate
    stats=$(dl_once "$host/$UPDATE_TRACK/?mode=json&os=linux" "$file" 10 "" 1)
    rc=$?
    read -r http connect seconds <<EOF
$stats
EOF
    case $http in 000 | '') http=0 ;; esac
    case $connect in 000 | '') connect=0 ;; esac
    ms=$(awk -v t="$seconds" 'BEGIN {printf "%.0f", 1000*t}')
    case $connect:$rc in
      407:*) reason=auth; break ;;
      403:*) reason=denied; break ;;
      [45]??:*) reason=tunnel ;;
      *:0)
        version=$(release_version "$file")
        if is_version "$version"; then
          printf '{"ok":true,"source":"%s","ms":%s,"http":%s,"version":%s}\n' \
            "$source" "$ms" "$http" "$(json_str "$version")"
          return 0
        fi
        reason=response ;;
      *:1 | *:4) reason=unsupported; break ;;
      *:5) reason=proxy_dns; break ;;
      *:6) reason=target_dns ;;
      *:7) reason=connect; break ;;
      *:22) reason=http ;;
      *:23) reason=storage; break ;;
      *:28) reason=timeout ;;
      *:35 | *:51 | *:60 | *:77) reason=tls ;;
      *:97) reason=socks ;;
      *) reason=transport ;;
    esac
  done
  printf '{"ok":false,"reason":"%s","source":"%s","ms":%s,"curl":%s,"http":%s,"connect":%s}\n' \
    "$reason" "$source" "$ms" "$rc" "$http" "$connect"
  return 1
)

update_check() {
  local json="$1" cur latest err=''
  config_load
  cur=$(ts_bin_version)
  if [ "$UPDATE_PROXY_INVALID" = 1 ]; then
    err=$INVALID_PROXY_MSG
  elif ! pick_downloader; then
    err="trusted system curl is unavailable; install the Release ZIP through your root manager"
  elif latest_version; then
    latest=$LATEST_VERSION
  else
    err="release list: $DL_ERR"
    DL_TLS=0
  fi
  write_update_cache "$cur" "$latest" "$err" || return 1
  if [ -n "$err" ]; then
    log_warn "update check: $err"
  else
    log_info "update check: installed $cur, $UPDATE_TRACK latest $latest"
  fi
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
    # A node that was already connecting or offline when the update started
    # cannot be required to come back online: the control server may be
    # unreachable, which is a network problem and not a broken binary.
    NeedsLogin | NeedsMachineAuth | Stopped | NoState | Starting) [ "$2" = daemon ] ;;
    *) return 1 ;;
  esac
}

# Why a health check did not pass. Without this the log said only that the
# update "did not become healthy", which hides the difference between a broken
# binary and a phone that cannot reach the control server.
health_hint() {
  local bs
  if [ -z "$(tailscaled_pid)" ]; then
    printf 'tailscaled is not running'
    return
  fi
  bs=$(backend_state)
  printf 'backend %s' "${bs:-unreachable}"
}

clear_staged_binaries() { rm -f "$BIN_DIR/.tailscale.new" "$BIN_DIR/.tailscaled.new"; }

# Stage and verify *both* files on the target filesystem while the current
# node is still running. A full filesystem or broken backup must not require
# shutting down a healthy daemon in order to find out.
stage_binaries() { # SRC_DIR VERSION
  local f
  clear_staged_binaries || return 1
  for f in tailscale tailscaled; do
    if ! copy_checked "$1/$f" "$BIN_DIR/.$f.new" || ! chmod 0755 "$BIN_DIR/.$f.new"; then
      clear_staged_binaries
      return 1
    fi
    chown 0:0 "$BIN_DIR/.$f.new" 2> /dev/null
    chcon u:object_r:system_file:s0 "$BIN_DIR/.$f.new" 2> /dev/null
  done
  if [ "$(timeout 10 "$BIN_DIR/.tailscale.new" version 2> /dev/null | head -n 1)" != "$2" ] ||
    [ "$(timeout 10 "$BIN_DIR/.tailscaled.new" --version 2> /dev/null | head -n 1)" != "$2" ]; then
    clear_staged_binaries
    return 1
  fi
}

commit_binaries() {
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
  # Every failure is worth a log line: without it a failed quick update left no
  # trace at all beyond the download it had started.
  [ "$2" = true ] || log_err "update: $3"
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

restore_staged_backup() { # backup version mode restore_state
  if ! cmd_stop > /dev/null || ! commit_binaries; then
    clear_staged_binaries
    return 1
  fi
  if [ "$4" = state ]; then
    restore_update_state "$1" || return 1
  fi
  start_and_check "$2" "$3" && rm -f "$UPDATE_PENDING"
}

update_apply() ( # [VERSION] json
  local want="$1" json="$2" arch cur work name tgz expect src mode backup previous
  [ ! -f "$UPDATE_PENDING" ] || { update_result "$json" false "restore the interrupted update with tsctl rollback first"; return 1; }
  if migration_pending || module_inactive; then
    update_result "$json" false "enable XIO and finish the staged migration before updating"
    return 1
  fi
  config_load
  [ "$UPDATE_PROXY_INVALID" = 0 ] || { update_result "$json" false "$INVALID_PROXY_MSG"; return 1; }
  arch=$(ts_arch) || { update_result "$json" false "unsupported installed architecture"; return 1; }
  cur=$(ts_bin_version)
  is_version "$cur" || { update_result "$json" false "could not read the installed version"; return 1; }
  pick_downloader || { update_result "$json" false "trusted system curl is unavailable; use the Release ZIP"; return 1; }
  if [ -z "$want" ]; then
    latest_version || { update_result "$json" false "release list: $DL_ERR"; return 1; }
    want=$LATEST_VERSION
    if ver_gt "$cur" "$want"; then
      update_result "$json" true "keeping $cur (newer than $UPDATE_TRACK $want)"
      return
    fi
  fi
  is_version "$want" || { update_result "$json" false "bad version: $want"; return 1; }
  if [ "$want" = "$cur" ]; then
    update_result "$json" true "already on $cur"
    return
  fi

  work=$(mktemp -d "$TMP_DIR/update.XXXXXX") ||
    { update_result "$json" false "could not stage the download"; return 1; }
  trap 'rm -rf "$work"; clear_staged_binaries' EXIT
  name=tailscale_${want}_${arch}
  tgz=$work/$name.tgz
  log_info "update: $cur -> $want ($arch) over verified HTTPS"
  [ "$json" = 1 ] || echo "downloading $name.tgz ..."
  update_progress checksum "$want"
  if ! official_dl "$UPDATE_TRACK/$name.tgz.sha256" "$tgz.sha256"; then
    update_result "$json" false "checksum download failed: $DL_ERR"
    return 1
  fi
  expect=$(awk '{ print $1; exit }' "$tgz.sha256")
  if ! printf '%s' "$expect" | grep -Eq '^[0-9a-f]{64}$'; then
    update_result "$json" false "invalid official checksum"
    return 1
  fi
  if ! fetch_archive "$name" "$tgz" "$want" "$expect"; then
    update_result "$json" false "$DL_ERR"
    return 1
  fi
  update_progress unpack "$want"
  src=$work/$name
  if ! tar -xzf "$tgz" -C "$work" "$name/tailscale" "$name/tailscaled" ||
    [ ! -f "$src/tailscale" ] || [ -L "$src/tailscale" ] || [ ! -f "$src/tailscaled" ] || [ -L "$src/tailscaled" ]; then
    update_result "$json" false "could not unpack both binaries; check free storage and the archive"
    return 1
  fi
  rm -f "$tgz"
  if ! stage_binaries "$src" "$want"; then
    update_result "$json" false "could not stage and verify both binaries for $want; check free storage and architecture"
    return 1
  fi
  rm -rf "$src"

  previous=$(active_backup) || previous=
  update_progress backup "$want"
  backup=$(save_backup "$cur") || { update_result "$json" false "could not back up the installed binaries"; return 1; }
  mode=$(running_mode)
  if migration_pending || module_inactive; then
    discard_generated_backup "$backup"
    update_result "$json" false "module disabled or migration pending; installed version unchanged"
    return 1
  fi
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

  update_progress install "$want"
  local reason="could not install binaries"
  if commit_binaries; then
    update_progress restart "$want"
    if start_and_check "$want" "$mode" && rm -f "$UPDATE_PENDING"; then
      discard_generated_backup "$previous"
      write_update_cache "$want" "$want" ""
      log_info "update: now on $want"
      [ "$UPDATE_WORKER" = 1 ] || update_description
      update_result "$json" true "updated $cur -> $want"
      return
    fi
    reason="health check failed ($(health_hint))"
  fi

  log_err "update: $want $reason, restoring $cur"
  update_progress restore "$cur"
  if stage_binaries "$backup" "$cur" && restore_staged_backup "$backup" "$cur" "$mode" state; then
    if select_backup "$previous"; then discard_generated_backup "$backup"; fi
    write_update_cache "$cur" "$want" "update to $want failed: $reason; restored and verified $cur"
    update_result "$json" false "update to $want failed: $reason; restored and verified $cur"
  else
    write_update_cache "$(ts_bin_version)" "$want" "update and recovery failed; run tsctl rollback"
    update_result "$json" false "update and recovery failed: $reason; the backup is retained ($(health_hint)). Run tsctl rollback"
  fi
)

cmd_update() {
  local sub="${1:-check}" json=0 detach=0 ver='' a
  [ $# -gt 0 ] && shift
  for a in "$@"; do
    case $a in
      --json) json=1 ;;
      --detach) detach=1 ;;
      *) [ -z "$ver" ] || die "update: expected a single version or proxy"; ver=$a ;;
    esac
  done
  case $sub in
    check | status) [ -z "$ver" ] || die "update: unexpected argument for $sub" ;;
  esac
  [ "$detach" = 0 ] || [ "$sub" = apply ] || die "update: only apply runs in the background"
  case $sub in
    check) update_check $json ;;
    test-proxy) proxy_probe "$ver" ;;
    apply)
      [ -z "$ver" ] || is_version "$ver" || { update_result "$json" false "bad version"; return 1; }
      if [ "$detach" = 1 ]; then
        update_start_worker apply "$ver"
      else
        with_operation_lock update_apply "$ver" "$json"
      fi ;;
    status) update_status_json ;;
    *) echo "usage: tsctl update check|apply|status|test-proxy [VERSION|PROXY] [--json] [--detach]" >&2; return 2 ;;
  esac
}

cmd_rollback() {
  local json=0 bk cur mode dir restore=binaries
  [ "$1" = --json ] && json=1
  config_load
  if migration_pending || module_inactive; then
    update_result "$json" false "enable XIO and finish the staged migration before rollback"
    return 1
  fi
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
  fi
  update_progress restore "$bk"
  if [ "$restore" = state ] && [ ! -f "$dir/state-absent" ] && [ ! -s "$dir/tailscaled.state" ]; then
    update_result "$json" false "backup state is missing; installed version unchanged"
    return 1
  fi
  if ! stage_binaries "$dir" "$bk"; then
    update_result "$json" false "could not stage and verify the backup for $bk; installed version unchanged"
    return 1
  fi
  if [ ! -f "$UPDATE_PENDING" ] && ! write_atomic "$UPDATE_PENDING" "$mode $restore"; then
    clear_staged_binaries
    update_result "$json" false "could not record the rollback"
    return 1
  fi
  if ! restore_staged_backup "$dir" "$bk" "$mode" "$restore"; then
    update_result "$json" false "rollback did not become healthy ($(health_hint)); backup retained"
    return 1
  fi
  if select_backup ""; then discard_generated_backup "$dir"; fi
  log_info "rollback: $cur -> $bk"
  rm -f "$UPDATE_CACHE"
  [ "$UPDATE_WORKER" = 1 ] || update_description
  update_result "$json" true "restored and verified $bk"
}
