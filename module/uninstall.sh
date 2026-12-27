#!/system/bin/sh
# Tailscale XIO - runs when the module is removed.
# The login state is kept by default so that reinstalling restores the same
# node; set KEEP_DATA_ON_UNINSTALL="0" in settings.conf to wipe everything.
MODDIR=${0%/*}
DATA_DIR=${TSX_DATA_DIR:-/data/adb/tailscale_xio}

if [ -f "$MODDIR/scripts/tsctl" ]; then
  shell=/system/bin/sh
  [ -x "$shell" ] || shell="sh"
  "$shell" "$MODDIR/scripts/tsctl" stop > /dev/null 2>&1 || exit 0
fi

# Deleting a node identity needs one explicit, unambiguous opt-out. A
# truncated value, duplicate entry or unreadable file keeps the state.
if awk '
  /^[[:space:]]*KEEP_DATA_ON_UNINSTALL([[:space:]]|=|$)/ {
    count++
    wipe = /^KEEP_DATA_ON_UNINSTALL=(0|"0"|\0470\047)([[:space:]]+#.*|[[:space:]]*)$/
  }
  END { exit !(count == 1 && wipe) }
' "$DATA_DIR/config/settings.conf" 2> /dev/null; then
  rm -rf "$DATA_DIR"
else
  rm -rf "$DATA_DIR/run" "$DATA_DIR/tmp"
fi
