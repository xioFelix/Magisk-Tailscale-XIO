# shellcheck shell=sh
# shellcheck disable=SC3043 # `local` is supported by both busybox ash and mksh.
# shellcheck disable=SC2034 # a library: variables are used by the scripts sourcing it.
#
# Tailscale XIO - shared definitions and helpers.
#
# Sourced by tsctl, customize.sh, action.sh and uninstall.sh. Everything here
# must work in busybox ash (Magisk/KernelSU/APatch) and in Android's mksh.
#
# Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.

MODID=tailscale_xio

# MODDIR is the installed module directory. Callers may set it before sourcing
# (customize.sh points it at $MODPATH); otherwise the standard path is used.
: "${MODDIR:=/data/adb/modules/$MODID}"

# Persistent data lives outside the module directory so that module updates and
# reinstalls never touch the node identity. TSX_DATA_DIR exists for tests only.
DATA_DIR=${TSX_DATA_DIR:-/data/adb/$MODID}
ADB_DIR=${TSX_ADB_DIR:-/data/adb}
CONF_DIR=$DATA_DIR/config
CONF_FILE=$CONF_DIR/settings.conf
STATE_DIR=$DATA_DIR/state
STATE_FILE=$STATE_DIR/tailscaled.state
RUN_DIR=$DATA_DIR/run
LOG_DIR=$DATA_DIR/logs
TMP_DIR=$DATA_DIR/tmp
BACKUP_DIR=$DATA_DIR/backup
MIGRATION_DIR=$DATA_DIR/migration
UPDATE_PENDING=$BACKUP_DIR/update-pending
# A quick update runs in a detached worker (see tsctl __update-worker) because a
# download plus a daemon restart easily outlives the WebUI call that started it.
UPDATE_PID=$RUN_DIR/update.pid
UPDATE_STATE=$RUN_DIR/update.state
UPDATE_RESULT=$RUN_DIR/update.result
RUNTIME_CONFIG=$RUN_DIR/daemon.conf

BIN_DIR=$MODDIR/bin
TAILSCALE=$BIN_DIR/tailscale
TAILSCALED=$BIN_DIR/tailscaled
SOCKET=$RUN_DIR/tailscaled.sock

TSD_LOG=$LOG_DIR/tailscaled.log
TSCTL_LOG=$LOG_DIR/tsctl.log

DEFAULT_DESC="Tailscale for rooted Android, tracking official releases. Unofficial, not affiliated with Tailscale Inc."

# ---------------------------------------------------------------------------
# Environment
# ---------------------------------------------------------------------------

now() { date +%s; }

is_android() { [ -f /system/build.prop ] || [ -x /system/bin/getprop ]; }

# Locate the root manager's busybox. Prints its path.
find_busybox() {
  local b d IFS=:
  for b in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox; do
    [ -x "$b" ] && { echo "$b"; return 0; }
  done
  # `command -v busybox` prints a bare applet name inside busybox ash, so walk
  # PATH for a real file instead.
  for d in $PATH; do
    [ -n "$d" ] && [ -x "$d/busybox" ] && [ ! -d "$d/busybox" ] && { echo "$d/busybox"; return 0; }
  done
  return 1
}

# The shell used to run tsctl in a new process.
self_shell() {
  if [ -n "$BB" ]; then echo "$BB sh"
  elif [ -x /system/bin/sh ]; then echo /system/bin/sh
  else echo sh
  fi
}

root_impl() {
  if [ -e /data/adb/apd ] || [ -n "$APATCH" ]; then echo apatch
  elif [ -e /data/adb/ksud ] || [ -n "$KSU" ]; then echo kernelsu
  elif [ -d /data/adb/magisk ]; then echo magisk
  else echo unknown
  fi
}

# Chinese UI text when the system locale is Chinese, English otherwise.
is_zh() {
  if [ -z "$_TSX_LANG" ]; then
    _TSX_LANG=$(getprop persist.sys.locale 2>/dev/null)
    [ -n "$_TSX_LANG" ] || _TSX_LANG=$(getprop ro.product.locale 2>/dev/null)
    [ -n "$_TSX_LANG" ] || _TSX_LANG=${LANG:-en}
  fi
  case $_TSX_LANG in zh*) return 0 ;; *) return 1 ;; esac
}

# t "中文" "English"
t() { if is_zh; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

ensure_dirs() {
  local d
  for d in "$DATA_DIR" "$CONF_DIR" "$STATE_DIR" "$RUN_DIR" "$LOG_DIR" "$TMP_DIR" "$BACKUP_DIR"; do
    [ -d "$d" ] || mkdir -p "$d" || return 1
  done
  # The state file holds the node's private keys.
  chmod 0700 "$DATA_DIR" "$STATE_DIR" 2>/dev/null
}

module_inactive() { [ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ]; }

migration_phase() { cat "$MIGRATION_DIR/phase" 2> /dev/null; }
migration_pending() { [ "$(migration_phase)" = pending ]; }

# A temporary file in the destination directory keeps the previous file intact
# if the source changes during the copy or the write fails.
copy_checked() {
  local source="$1" target="$2" tmp
  [ ! -d "$target" ] || return 1
  tmp=$(mktemp "$target.XXXXXX") || return 1
  if [ -s "$source" ] && cp "$source" "$tmp" && cmp -s "$source" "$tmp" && chmod 0600 "$tmp" &&
    mv -f "$tmp" "$target"; then
    return 0
  fi
  rm -f "$tmp"
  return 1
}

write_atomic() { # PATH LINE
  local tmp
  [ ! -d "$1" ] || return 1
  tmp=$(mktemp "$1.XXXXXX") || return 1
  if printf '%s\n' "$2" > "$tmp" && mv -f "$tmp" "$1"; then
    return 0
  fi
  rm -f "$tmp"
  return 1
}

# Releases before the transactional updater leave a real backup/bin directory.
active_backup() {
  local name
  name=$(cat "$BACKUP_DIR/current" 2> /dev/null)
  if [ "$name" = none ]; then
    return 1
  fi
  if [ -z "$name" ]; then
    name=bin
  fi
  case $name in bin | bin.??????)
    case $name in */*) return 1 ;; esac
    [ -s "$BACKUP_DIR/$name/VERSION" ] && printf '%s\n' "$BACKUP_DIR/$name" ;;
  *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------

file_size() { stat -c %s "$1" 2>/dev/null || echo 0; }

# rotate_file FILE MAX_KB [copytruncate]
# tailscaled keeps its log open with O_APPEND, so that file is copied and
# truncated; tsctl's own log is simply renamed.
rotate_file() {
  local f="$1" max=$((${2:-1024} * 1024))
  [ -f "$f" ] || return 0
  [ "$(file_size "$f")" -gt "$max" ] || return 0
  if [ "$3" = copytruncate ]; then
    cp -f "$f" "$f.1" && : > "$f"
  else
    mv -f "$f" "$f.1"
  fi
}

_log() {
  local lvl="$1"
  shift
  [ -d "$LOG_DIR" ] || mkdir -p "$LOG_DIR" 2>/dev/null || return 0
  printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$lvl" "$*" >> "$TSCTL_LOG" 2>/dev/null
}
log_info() { _log INFO "$@"; }
log_warn() { _log WARN "$@"; }
log_err() { _log ERROR "$@"; }

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
# settings.conf is parsed, not sourced: a typo in it must never break boot, and
# only whitelisted keys with validated values are accepted.

CONFIG_KEYS="TS_TUN TS_PORT TS_SOCKS5 TS_SOCKS5_ADDR TS_HTTP_PROXY TS_HTTP_PROXY_ADDR TS_NO_LOGS TS_VERBOSE TS_EXTRA_ARGS UPDATE_TRACK UPDATE_MIRRORS UPDATE_PROXY STATUS_IN_DESCRIPTION KEEP_DATA_ON_UNINSTALL LOG_MAX_KB"

config_defaults() {
  TS_TUN=userspace-networking
  TS_PORT=41641
  TS_SOCKS5=0
  TS_SOCKS5_ADDR=127.0.0.1:1055
  TS_HTTP_PROXY=0
  TS_HTTP_PROXY_ADDR=127.0.0.1:1056
  TS_NO_LOGS=1
  TS_VERBOSE=0
  TS_EXTRA_ARGS=
  UPDATE_TRACK=stable
  UPDATE_MIRRORS=https://dl.tailscale.com
  UPDATE_PROXY=
  UPDATE_PROXY_INVALID=0
  STATUS_IN_DESCRIPTION=1
  KEEP_DATA_ON_UNINSTALL=1
  LOG_MAX_KB=1024
}

# Non-negative integer of at most 12 digits (timestamps have 10).
is_uint() {
  case $1 in '' | *[!0-9]*) return 1 ;; esac
  [ ${#1} -le 12 ]
}

valid_port() {
  case $1 in '' | *[!0-9]* | 0?*) return 1 ;; esac
  [ "${#1}" -le 5 ] && [ "$1" -le 65535 ]
}

valid_listen_addr() {
  local host="${1%:*}" port="${1##*:}" octet IFS=.
  [ "$host" != "$1" ] || return 1
  valid_port "$port" && [ "$port" -ge 1 ] || return 1
  case $host in localhost | 0.0.0.0 | '[::1]' | '[::]') return 0 ;; esac
  case $host in '' | .* | *. | *..* | *[!0-9.]*) return 1 ;; esac
  # shellcheck disable=SC2086 # split the four decimal octets on dots
  set -- $host
  [ "$#" = 4 ] || return 1
  for octet do
    valid_port "$octet" && [ "$octet" -le 255 ] || return 1
  done
}

# No credentials, queries, fragments or shell metacharacters. Mirrors are
# HTTPS roots. Proxies are bare endpoints with an explicit port.
valid_update_endpoint() {
  local url="$1" mode="$2" authority host port
  [ "${#url}" -le 256 ] || return 1
  case $url in *[!a-zA-Z0-9.:/_-]*) return 1 ;; esac
  case $mode:$url in
    mirror:https://*) ;;
    proxy:http://* | proxy:https://* | proxy:socks5://* | proxy:socks5h://*) ;;
    *) return 1 ;;
  esac
  authority=${url#*://}
  if [ "$mode" = proxy ]; then
    case $authority in */* | *: | *:*:*) return 1 ;; *:*) ;; *) return 1 ;; esac
  else
    case ${authority%/}/ in */../* | */./* | *//* | *.tgz/) return 1 ;; esac
    authority=${authority%%/*}
  fi
  host=${authority%%:*}
  case $host in '' | [.-]* | *[.-] | *..* | *[!a-zA-Z0-9.-]*) return 1 ;; esac
  if [ "$authority" != "$host" ]; then
    port=${authority#*:}
    valid_port "$port" && [ "$port" -ge 1 ] || return 1
  fi
  return 0
}

valid_mirrors() {
  local rest="$1" item count=0 seen=,https://pkgs.tailscale.com,
  case $rest in '') return 0 ;; ,* | *, | *,,*) return 1 ;; esac
  while [ -n "$rest" ]; do
    item=${rest%%,*}
    count=$((count + 1))
    [ "$count" -le 3 ] && valid_update_endpoint "$item" mirror || return 1
    case $seen in *,"${item%/}",*) return 1 ;; esac
    seen=$seen${item%/},
    [ "$rest" != "$item" ] || break
    rest=${rest#*,}
  done
  return 0
}

config_valid() {
  local k="$1" v="$2"
  # grep evaluates each line separately. All settings must fit on one line.
  case $v in *'
'*) return 1 ;; esac
  case $k in
    TS_TUN)
      [ "$v" = userspace-networking ] && return 0
      # A kernel interface name (IFNAMSIZ is 16 including the NUL).
      printf '%s' "$v" | grep -Eq '^[a-z][a-z0-9_]{0,14}$' ;;
    TS_PORT) valid_port "$v" ;;
    TS_SOCKS5 | TS_HTTP_PROXY | TS_NO_LOGS | STATUS_IN_DESCRIPTION | KEEP_DATA_ON_UNINSTALL)
      case $v in 0 | 1) return 0 ;; *) return 1 ;; esac ;;
    TS_SOCKS5_ADDR | TS_HTTP_PROXY_ADDR) valid_listen_addr "$v" ;;
    TS_VERBOSE) case $v in [0-9]) return 0 ;; *) return 1 ;; esac ;;
    TS_EXTRA_ARGS) [ -z "$v" ] || printf '%s' "$v" | grep -Eq '^[A-Za-z0-9 =._:/,@+-]+$' ;;
    UPDATE_MIRRORS) valid_mirrors "$v" ;;
    UPDATE_PROXY) [ -z "$v" ] || valid_update_endpoint "$v" proxy ;;
    UPDATE_TRACK) case $v in stable | unstable) return 0 ;; *) return 1 ;; esac ;;
    LOG_MAX_KB) case $v in 0*) return 1 ;; esac
      is_uint "$v" && [ "$v" -ge 64 ] && [ "$v" -le 102400 ] ;;
    *) return 1 ;;
  esac
}

is_config_key() {
  case $1 in '' | *[!A-Z0-9_]*) return 1 ;; esac
  case " $CONFIG_KEYS " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}

config_load() { # [ONLY_KEY] resets defaults, then reads matching settings
  config_defaults
  [ -f "$CONF_FILE" ] || return 0
  local line key val
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in '' | '#'* | ' '* | '	'*) continue ;; esac
    case $line in *=*) ;; *) continue ;; esac
    key=${line%%=*}
    [ -z "$1" ] || [ "$1" = "$key" ] || continue
    val=${line#*=}
    case $val in
      \"*) val=${val#\"}; val=${val%%\"*} ;;
      \'*) val=${val#\'}; val=${val%%\'*} ;;
      *) val=${val%%[ 	]*} ;;
    esac
    is_config_key "$key" || continue
    # A broken or incomplete proxy address must never turn an update into a
    # direct request. An explicit, valid save replaces all copies of this key.
    if [ "$key" = UPDATE_PROXY ]; then
      case ${line#*=} in
        \"*\"* | \'*\'* | '') ;;
        \"* | \'* | ' '* | '	'*) UPDATE_PROXY_INVALID=1; continue ;;
      esac
    fi
    if config_valid "$key" "$val"; then
      eval "$key=\$val"
    elif [ "$key" = UPDATE_PROXY ]; then
      UPDATE_PROXY_INVALID=1
    else
      log_warn "config: ignoring invalid value for $key"
    fi
  done < "$CONF_FILE"
}

# Stage every pair together. A bad proxy must not commit half of a network
# settings form or overwrite a concurrent switch change.
config_set() (
  local stage
  [ $(( $# % 2 )) = 0 ] || { echo "expected key/value pairs" >&2; return 2; }
  exec 5>> "$CONF_DIR/settings.lock" || return 1
  flock 5 || return 1
  stage=$(mktemp "$CONF_DIR/settings.XXXXXX") || return 1
  trap 'rm -f "$stage" "$stage.tmp.$$"' EXIT
  [ ! -f "$CONF_FILE" ] || cat "$CONF_FILE" > "$stage" || return 1
  while [ $# -ge 2 ]; do
    config_stage "$1" "$2" "$stage" || return 2
    shift 2
  done
  chmod 0600 "$stage" && mv -f "$stage" "$CONF_FILE"
)

config_stage() {
  local key="$1" val="$2" stage="$3" tmp
  is_config_key "$key" || { echo "unknown setting: $key" >&2; return 2; }
  config_valid "$key" "$val" || { echo "invalid value for $key" >&2; return 2; }
  tmp=$stage.tmp.$$
  awk -v k="$key" -v v="$val" '
    BEGIN { line = k "=\"" v "\""; done = 0 }
    index($0, k "=") == 1 { if (!done) { print line; done = 1 } next }
    { print }
    END { if (!done) print line }
  ' "$stage" > "$tmp" && mv -f "$tmp" "$stage"
}

# Prints the effective configuration as a JSON object. Values are validated
# against strict patterns, so they never contain quotes or backslashes.
config_json() {
  local k v sep=''
  printf '{'
  for k in $CONFIG_KEYS; do
    eval "v=\$$k"
    printf '%s"%s":"%s"' "$sep" "$k" "$v"
    sep=,
  done
  printf '}'
}

# Save what this specific daemon was launched with. No WebUI session flag or
# file timestamp can detect edits made from a terminal, or changes reverted
# before a restart. Never duplicate the contents of advanced flags here.
runtime_value() {
  # Only called with keys from CONFIG_KEYS. Avoid a subshell per field on
  # every status poll. The caller scopes this variable with local.
  eval "runtime_field=\$$1"
  if [ "$1" = TS_EXTRA_ARGS ] && [ -n "$runtime_field" ]; then
    runtime_field=$(printf '%s' "$runtime_field" | sha256sum)
    runtime_field=${runtime_field%% *}
  fi
}

save_runtime_config() {
  local key runtime_field lines="pid=$1"
  for key in $CONFIG_KEYS; do
    case $key in TS_*) ;; *) continue ;; esac
    runtime_value "$key"
    lines="$lines
$key=$runtime_field"
  done
  write_atomic "$RUNTIME_CONFIG" "$lines"
}

# The caller has already loaded the saved configuration. Return unknown for
# older supervisors, a stopped service, or a snapshot from a different PID.
read_runtime_config() {
  local line key val runtime_field
  LIVE_TUN='' LIVE_SOCKS='' LIVE_HTTP='' PENDING_KEYS=''
  [ -n "$1" ] && [ -s "$RUNTIME_CONFIG" ] || return 1
  {
    IFS= read -r line && [ "$line" = "pid=$1" ] || return 1
    for key in $CONFIG_KEYS; do
      case $key in TS_*) ;; *) continue ;; esac
      IFS= read -r line && [ "${line%%=*}" = "$key" ] || return 1
      val=${line#*=}
      case $key in
        TS_TUN) LIVE_TUN=$val ;;
        TS_SOCKS5) LIVE_SOCKS=$val ;;
        TS_HTTP_PROXY) LIVE_HTTP=$val ;;
        TS_SOCKS5_ADDR) if [ "$LIVE_SOCKS" = 1 ]; then LIVE_SOCKS=$val; else LIVE_SOCKS=; fi ;;
        TS_HTTP_PROXY_ADDR) if [ "$LIVE_HTTP" = 1 ]; then LIVE_HTTP=$val; else LIVE_HTTP=; fi ;;
      esac
      runtime_value "$key"
      if [ "$val" != "$runtime_field" ]; then
        PENDING_KEYS="${PENDING_KEYS:+$PENDING_KEYS }$key"
      fi
    done
  } < "$RUNTIME_CONFIG"
}

runtime_json() {
  local key sep=''
  read_runtime_config "$1" || { printf null; return; }
  printf '{"mode":%s,"socks5":%s,"httpProxy":%s,"pending":[' \
    "$(json_str "$LIVE_TUN")" "$(json_str "$LIVE_SOCKS")" "$(json_str "$LIVE_HTTP")"
  for key in $PENDING_KEYS; do
    printf '%s"%s"' "$sep" "$key"
    sep=,
  done
  printf ']}'
}

# ---------------------------------------------------------------------------
# JSON / text helpers
# ---------------------------------------------------------------------------

# JSON string literal for arbitrary single-line text.
json_str() {
  printf '"%s"' "$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\000-\037')"
}

json_bool() { if [ "$1" = 1 ]; then printf true; else printf false; fi; }

json_num() {
  is_uint "$1" || { printf null; return; }
  local n="$1"
  while [ "${n#0}" != "$n" ]; do n=${n#0}; done
  printf '%s' "${n:-0}"
}

# Prints "null" when the input does not look like a JSON object.
json_or_null() {
  case $1 in '{'*'}') printf '%s' "$1" ;; *) printf null ;; esac
}

is_json_object() {
  [ -s "$1" ] && [ "$(json_or_null "$(cat "$1")")" != null ]
}

# Collapses arbitrary text onto one line so that it stays a single log record
# and a single JSON string. curl and tailscaled both produce multi-line output.
single_line() {
  printf '%s' "$1" | tr '\n\r\t' '   ' | tr -s ' ' | sed -e 's/^ //' -e 's/ $//' | cut -c 1-300
}

is_version() {
  case $1 in '' | *[!0-9.]*) return 1 ;; esac
  printf '%s' "$1" | grep -Eq '^[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}$'
}

# ver_gt A B: true when version A is newer than B (numeric x.y.z).
ver_gt() {
  local a1 a2 a3 b1 b2 b3 IFS=.
  # shellcheck disable=SC2086
  set -- $1 $2
  a1=${1:-0} a2=${2:-0} a3=${3:-0} b1=${4:-0} b2=${5:-0} b3=${6:-0}
  [ "$a1" -gt "$b1" ] && return 0; [ "$a1" -lt "$b1" ] && return 1
  [ "$a2" -gt "$b2" ] && return 0; [ "$a2" -lt "$b2" ] && return 1
  [ "$a3" -gt "$b3" ]
}

prop_get() { sed -n "s/^$1=//p" "$2" 2>/dev/null | head -n 1; }

# ---------------------------------------------------------------------------
# Processes
# ---------------------------------------------------------------------------

# True for a live (non-zombie) process. Uses only shell builtins.
pid_alive() {
  local p="$1" k v
  case $p in '' | 0* | *[!0-9]*) return 1 ;; esac
  [ -r "/proc/$p/status" ] || return 1
  while read -r k v _; do
    if [ "$k" = "State:" ]; then
      [ "$v" != Z ] && [ "$v" != X ]
      return
    fi
  done 2> /dev/null < "/proc/$p/status"
  return 1
}

pid_cmdline_has() {
  tr '\0' '\n' 2>/dev/null < "/proc/$1/cmdline" | grep -qxF -- "$2"
}

read_pidfile() {
  local p=''
  [ -f "$1" ] && { read -r p _ < "$1"; } 2> /dev/null
  echo "$p"
}

tailscaled_pid() {
  local p
  p=$(read_pidfile "$RUN_DIR/tailscaled.pid")
  pid_alive "$p" && pid_cmdline_has "$p" "$TAILSCALED" && echo "$p"
}

supervisor_pid() {
  local p
  p=$(read_pidfile "$RUN_DIR/supervisor.pid")
  pid_alive "$p" && pid_cmdline_has "$p" "$MODDIR/scripts/tsctl" && pid_cmdline_has "$p" "__supervise" && echo "$p"
}

# True while a quick update (or a rollback) is running in the detached worker.
update_running() {
  local p
  p=$(read_pidfile "$UPDATE_PID")
  pid_alive "$p" && pid_cmdline_has "$p" "$MODDIR/scripts/tsctl" && pid_cmdline_has "$p" "__update-worker"
}

# Another tailscaled (for example the old module's) would fight ours over the
# same node identity. Prints "PID EXE" of the first one found.
foreign_tailscaled() {
  local d p comm exe
  for d in /proc/[0-9]*; do
    p=${d#/proc/}
    [ "$p" = "$1" ] && continue
    comm=
    { read -r comm < "$d/comm"; } 2>/dev/null
    [ "$comm" = tailscaled ] || continue
    exe=$(readlink "$d/exe" 2>/dev/null) || continue
    case $exe in
      "$TAILSCALED" | "$TAILSCALED "*) continue ;;
      */tailscaled | */tailscaled\ *) echo "$p $exe"; return 0 ;;
    esac
  done
  return 1
}

set_oom_adj() {
  [ -w "/proc/$1/oom_score_adj" ] && echo "$2" > "/proc/$1/oom_score_adj" 2>/dev/null
  return 0
}

# A process started from a WebUI or manager app inherits the app's cgroup and
# would be frozen or killed together with the app. Move into the root groups.
escape_cgroup() {
  is_android || return 0
  local f
  for f in /sys/fs/cgroup/cgroup.procs /acct/cgroup.procs /dev/cg2_bpf/cgroup.procs; do
    [ -w "$f" ] && echo "$$" > "$f" 2>/dev/null
  done
  return 0
}

# Runs a command fully detached from the caller's session.
spawn_detached() {
  if command -v setsid > /dev/null 2>&1; then
    setsid "$@" < /dev/null > /dev/null 2>&1 &
  else
    nohup "$@" < /dev/null > /dev/null 2>&1 &
  fi
}

# Android's kernel hostname is "localhost", and the official Linux tailscaled
# reports it as the machine name. The old magisk-tailscaled build reported
# "<manufacturer>-<model>" instead; producing the same name keeps the node's
# machine name and MagicDNS name unchanged after migrating.
# shellcheck disable=SC2018,SC2019 # ASCII only, like the Go original
sanitize_hostname() {
  printf '%s' "$1" | tr 'A-Z' 'a-z' | tr '_ ' '--' | tr -cd 'a-z0-9-' |
    sed -e 's/--*/-/g' -e 's/^-//' -e 's/-$//' | cut -c 1-63 | sed 's/-$//'
}

# Prints the hostname tailscaled should see, or nothing to keep the kernel's.
device_hostname() {
  if [ -n "$TSX_HOSTNAME" ]; then echo "$TSX_HOSTNAME"; return 0; fi
  local h
  h=$(cat /proc/sys/kernel/hostname 2> /dev/null)
  case $h in '' | localhost | localhost.* | node) ;; *) return 0 ;; esac
  is_android || return 0
  sanitize_hostname "$(getprop ro.product.manufacturer)-$(getprop ro.product.model)"
}

# ---------------------------------------------------------------------------
# Tailscale CLI
# ---------------------------------------------------------------------------

ts_cli() {
  timeout "${TS_CLI_TIMEOUT:-10}" "$TAILSCALE" --socket="$SOCKET" "$@"
}

# Version of the installed tailscale binary, cached by file mtime.
ts_bin_version() {
  local cache="$RUN_DIR/ts_version" m cm cv v
  [ -x "$TAILSCALE" ] || return 0
  m=$(stat -c '%i:%s:%Y' "$TAILSCALE" 2>/dev/null)
  if [ -f "$cache" ]; then
    read -r cm cv < "$cache"
    [ -n "$m" ] && [ "$cm" = "$m" ] && [ -n "$cv" ] && { echo "$cv"; return 0; }
  fi
  v=$(timeout 10 "$TAILSCALE" version 2>/dev/null | head -n 1)
  [ -n "$v" ] || return 0
  [ -d "$RUN_DIR" ] && write_atomic "$cache" "$m $v" 2>/dev/null
  echo "$v"
}

# Pretty-printed `status --json` puts one key per line, so top-level string
# fields can be read without a JSON parser.
json_field() {
  sed -n "s/^[[:space:]]*\"$1\":[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1
}

backend_state() {
  ts_cli status --json 2>/dev/null | json_field BackendState
}

# ---------------------------------------------------------------------------
# Daemon state and the module description shown in the root manager
# ---------------------------------------------------------------------------

# stopped | disabled | updating | starting | running | backoff | crashloop | conflict
daemon_state() {
  if module_inactive; then echo disabled; return; fi
  if migration_pending; then echo migration-pending; return; fi
  if update_running; then echo updating; return; fi
  if [ -f "$UPDATE_PENDING" ]; then echo recovery-required; return; fi
  if [ -z "$(supervisor_pid)" ]; then
    if [ -n "$(tailscaled_pid)" ]; then echo unsupervised; else echo stopped; fi
    return
  fi
  local s=''
  [ -f "$RUN_DIR/state" ] && read -r s < "$RUN_DIR/state"
  echo "${s:-starting}"
}

status_text() {
  local st="$1" bs ip
  case $st in
    running)
      bs=$(backend_state)
      case $bs in
        Running)
          ip=$(ts_cli ip -4 2>/dev/null | head -n 1)
          echo "✅ $(t '已连接' 'Connected') · ${ip:-?} · Tailscale $(ts_bin_version)" ;;
        NeedsLogin) echo "🔑 $(t '需要登录：打开 WebUI 或运行 tsctl login' 'Login required: open the WebUI or run tsctl login')" ;;
        NeedsMachineAuth) echo "⏳ $(t '等待管理员在后台批准此设备' 'Waiting for admin approval')" ;;
        Stopped) echo "⏸️ $(t '已断开（tailscale down）' 'Disconnected (tailscale down)')" ;;
        Starting | NoState | '') echo "🔄 $(t '连接中' 'Connecting')" ;;
        *) echo "ℹ️ $bs" ;;
      esac ;;
    starting) echo "🔄 $(t '启动中' 'Starting')" ;;
    updating) echo "⬆️ $(t '正在更新 Tailscale' 'Updating Tailscale')" ;;
    backoff) echo "⚠️ $(t 'tailscaled 已退出，正在重试' 'tailscaled exited, retrying')" ;;
    crashloop) echo "❌ $(t 'tailscaled 反复崩溃，请查看日志' 'tailscaled keeps crashing, check the logs')" ;;
    unsupervised) echo "⚠️ $(t '守护进程失去监控，请重启服务' 'Supervisor missing; restart the service')" ;;
    conflict) echo "⚠️ $(t '检测到其他 tailscaled 进程（旧模块？），已暂停' 'Another tailscaled is running (old module?), paused')" ;;
    migration-pending) echo "⏸️ $(t '旧模块仍在使用，等待迁移' 'Legacy module is still in use; migration is pending')" ;;
    recovery-required) echo "⚠️ $(t '快更中断，请运行 tsctl rollback' 'Quick update interrupted; run tsctl rollback')" ;;
    disabled) echo "⏸️ $(t '模块已停用' 'Module disabled')" ;;
    stopped) echo "⏹️ $(t '已停止' 'Stopped')" ;;
    *) echo "$st" ;;
  esac
}

# update_description [STATE]
# The supervisor can outlive configuration changes. Isolate the refresh from
# its runtime flags, and keep slow daemon queries outside the write lock.
update_description() (
  local prop="$MODDIR/module.prop" base text cur tmp
  [ -f "$prop" ] || return 0
  base=$(cat "$MODDIR/description.txt" 2>/dev/null)
  [ -n "$base" ] || base=$DEFAULT_DESC
  config_load STATUS_IN_DESCRIPTION
  if [ "$STATUS_IN_DESCRIPTION" = 1 ]; then
    text="$(status_text "${1:-$(daemon_state)}") ｜ $base"
  else
    text=$base
  fi
  # A concurrent config set may have completed while status_text was waiting.
  # Its own refresh will publish the new setting, so discard stale output.
  local enabled="$STATUS_IN_DESCRIPTION"
  exec 6>> "$RUN_DIR/description.lock" || return 1
  flock 6 || return 1
  config_load STATUS_IN_DESCRIPTION
  [ "$enabled" = "$STATUS_IN_DESCRIPTION" ] || return 0
  cur=$(prop_get description "$prop")
  [ "$cur" = "$text" ] && return 0
  tmp=$prop.tmp.$$
  awk -v d="$text" '
    /^description=/ { if (!done) { print "description=" d; done = 1 } next }
    { print }
    END { if (!done) print "description=" d }
  ' "$prop" > "$tmp" && mv -f "$tmp" "$prop"
)
