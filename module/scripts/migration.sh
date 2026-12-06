# shellcheck shell=sh
# shellcheck disable=SC3043
#
# Stage legacy migration without changing the installed legacy module. The
# operator can prepare the next boot or restore the original boot behavior.

LEGACY_MOD=$ADB_DIR/modules/magisk-tailscaled
LEGACY_STATE=$ADB_DIR/tailscale/tailscaled.state
LEGACY_ALT_STATE=$ADB_DIR/tailscale/tmp/tailscaled.state
LEGACY_SERVICE=$ADB_DIR/service.d/tailscaled_service.sh
PARKED_SERVICE=$MIGRATION_DIR/legacy-service.sh

legacy_present() { [ -f "$LEGACY_MOD/module.prop" ] || [ -f "$LEGACY_SERVICE" ]; }

snapshot_legacy_state() {
  local source
  [ ! -e "$DATA_DIR/.no-migrate" ] || return 0
  if [ -s "$LEGACY_STATE" ]; then
    source=$LEGACY_STATE
    # BusyBox ash and Android mksh support -nt.
    # shellcheck disable=SC3013
    if [ -s "$LEGACY_ALT_STATE" ] && [ "$LEGACY_ALT_STATE" -nt "$source" ]; then
      source=$LEGACY_ALT_STATE
    fi
  elif [ -s "$LEGACY_ALT_STATE" ]; then
    source=$LEGACY_ALT_STATE
  else
    [ ! -e "$LEGACY_STATE" ] && [ ! -e "$LEGACY_ALT_STATE" ]
    return
  fi
  mkdir -p "$MIGRATION_DIR" && copy_checked "$source" "$MIGRATION_DIR/legacy.state"
}

stage_migration() {
  [ "$(migration_phase)" != prepared ] || return 0
  if legacy_present; then
    [ ! -e "$LEGACY_MOD/remove" ] || return 1
    mkdir -p "$MIGRATION_DIR" && snapshot_legacy_state &&
      touch "$MODDIR/skip_mount" && write_atomic "$MIGRATION_DIR/phase" pending
    return
  fi
  [ ! -s "$STATE_FILE" ] && [ ! -e "$DATA_DIR/.no-migrate" ] || return 0
  [ -e "$LEGACY_STATE" ] || [ -e "$LEGACY_ALT_STATE" ] || return 0
  snapshot_legacy_state && copy_checked "$MIGRATION_DIR/legacy.state" "$STATE_FILE"
}

migration_prepare() {
  if [ "$(migration_phase)" = prepared ]; then
    echo "Migration already prepared. Reboot to start XIO."
    return 0
  fi
  migration_pending || die "no staged legacy migration"
  module_inactive && die "enable XIO in the root manager before preparing migration"
  [ ! -e "$LEGACY_MOD/remove" ] || die "cancel the pending removal of magisk-tailscaled first"
  legacy_present || [ -f "$PARKED_SERVICE" ] || die "legacy module and boot script are missing"
  snapshot_legacy_state || die "could not verify the legacy state snapshot"
  if [ ! -s "$STATE_FILE" ] && [ -s "$MIGRATION_DIR/legacy.state" ] && [ ! -e "$DATA_DIR/.no-migrate" ]; then
    copy_checked "$MIGRATION_DIR/legacy.state" "$STATE_FILE" || die "could not copy the legacy state into XIO"
  fi

  if [ -d "$LEGACY_MOD" ] && [ ! -e "$LEGACY_MOD/disable" ]; then
    touch "$MIGRATION_DIR/reenable-legacy" "$LEGACY_MOD/disable" ||
      die "could not disable the legacy module for the next boot; run 'tsctl migrate restore'"
  fi
  if [ -f "$LEGACY_SERVICE" ]; then
    if [ -e "$PARKED_SERVICE" ] || ! mv "$LEGACY_SERVICE" "$PARKED_SERVICE"; then
      die "could not park the legacy boot script; run 'tsctl migrate restore'"
    fi
  fi
  if ! rm -f "$MODDIR/skip_mount" || ! write_atomic "$MIGRATION_DIR/phase" prepared; then
    die "could not finish preparing migration; run 'tsctl migrate restore'"
  fi
  log_info "migration: prepared, legacy module retained"
  echo "Migration prepared. Reboot, then verify the node and the services it uses."
}

migration_restore() {
  case $(migration_phase) in pending | prepared) ;; *) die "no staged legacy migration" ;; esac
  [ ! -e "$LEGACY_MOD/remove" ] || die "cancel the pending removal of magisk-tailscaled first"
  if [ ! -f "$LEGACY_MOD/module.prop" ] && [ ! -f "$ADB_DIR/tailscale/scripts/start.sh" ]; then
    die "legacy module is missing; reinstall its Full ZIP and restore its backup"
  fi
  if [ -e "$PARKED_SERVICE" ] && [ -e "$LEGACY_SERVICE" ]; then
    die "the legacy boot script path is in use; both copies were kept"
  fi
  if ! touch "$MODDIR/skip_mount" || ! write_atomic "$MIGRATION_DIR/phase" pending; then
    die "could not put XIO back in the staged state"
  fi
  cmd_stop > /dev/null || die "could not stop XIO"
  if [ -e "$PARKED_SERVICE" ]; then
    mv "$PARKED_SERVICE" "$LEGACY_SERVICE" || die "could not restore the legacy boot script"
  fi
  if [ -e "$MIGRATION_DIR/reenable-legacy" ]; then
    rm -f "$LEGACY_MOD/disable" "$MIGRATION_DIR/reenable-legacy" || die "could not re-enable the legacy module"
  fi
  log_info "migration: restored legacy boot behavior"
  echo "Legacy boot behavior restored. Reboot to return to the legacy module."
}

cmd_migrate() {
  case ${1:-status} in
    status)
      local phase
      phase=$(migration_phase)
      echo "migration: ${phase:-none}"
      ;;
    prepare) migration_prepare ;;
    restore) migration_restore ;;
    *) die "usage: tsctl migrate status|prepare|restore" ;;
  esac
}
