#!/system/bin/sh
# Tailscale XIO - late_start service script (non-blocking).
# Waits for boot to complete, then hands over to `tsctl boot`, which starts
# the supervisor that owns tailscaled.
MODDIR=${0%/*}

(
  until [ "$(getprop sys.boot_completed)" = 1 ]; do
    sleep 2
  done
  exec /system/bin/sh "$MODDIR/scripts/tsctl" boot
) < /dev/null > /dev/null 2>&1 &
