# shellcheck shell=sh
# shellcheck disable=SC3043,SC2034
#
# Tailscale XIO installer. Sourced by the Magisk / KernelSU / APatch module
# installer after the zip is extracted to $MODPATH. Do not call `exit` here.
#
# Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.

MODDIR=$MODPATH
# shellcheck source=module/scripts/common.sh
. "$MODPATH/scripts/common.sh"

# Modules this one replaces. Their node state is copied over so the device
# keeps its identity (same 100.x address, no new login).
ADB=${TSX_ADB_DIR:-/data/adb}
OLD_MODULES="magisk-tailscaled"
OLD_STATE_FILES="$ADB/tailscale/tailscaled.state $ADB/tailscale/tmp/tailscaled.state"
OLD_GENERAL_SCRIPTS="$ADB/service.d/tailscaled_service.sh"

ui_print " "
ui_print "  Tailscale XIO $(prop_get version "$MODPATH/module.prop")"
ui_print "  by xioFelix · $(t '非官方模块，与 Tailscale Inc. 无关' 'unofficial, not affiliated with Tailscale Inc.')"
ui_print " "

# --- Root implementation -----------------------------------------------------
if [ "$KSU" = true ]; then
  ui_print "- KernelSU $KSU_VER ($KSU_VER_CODE)"
elif [ "$APATCH" = true ]; then
  ui_print "- APatch $APATCH_VER ($APATCH_VER_CODE)"
else
  ui_print "- Magisk $MAGISK_VER ($MAGISK_VER_CODE)"
fi

# --- Binaries for this CPU ---------------------------------------------------
case $ARCH in
  arm64 | arm | x64 | x86) ;;
  *) abort "! $(t '不支持的架构' 'Unsupported architecture'): $ARCH" ;;
esac
if [ ! -f "$MODPATH/bin/$ARCH/tailscaled" ] || [ ! -f "$MODPATH/bin/$ARCH/tailscale" ]; then
  abort "! $(t "此安装包不含 $ARCH 架构的二进制，请下载对应架构的版本" "This package has no binaries for $ARCH")"
fi
mv -f "$MODPATH/bin/$ARCH/tailscale" "$MODPATH/bin/$ARCH/tailscaled" "$MODPATH/bin/"
for d in "$MODPATH"/bin/*/; do
  [ -d "$d" ] && rm -rf "$d"
done
ui_print "- $(t '架构' 'Architecture'): $ARCH"

# --- Data directory and settings -----------------------------------------------
ensure_dirs
if [ ! -f "$CONF_FILE" ]; then
  cp -f "$MODPATH/defaults/settings.conf" "$CONF_FILE"
  ui_print "- $(t '已创建默认配置' 'Created default settings'): $CONF_FILE"
else
  # Keep the user's values; add settings introduced by newer versions.
  added=0
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in [A-Z]*=*) ;; *) continue ;; esac
    key=${line%%=*}
    if ! grep -q "^$key=" "$CONF_FILE"; then
      printf '%s\n' "$line" >> "$CONF_FILE"
      added=$((added + 1))
    fi
  done < "$MODPATH/defaults/settings.conf"
  ui_print "- $(t '保留现有配置' 'Kept existing settings')"
  [ "$added" -gt 0 ] && ui_print "  $(t "新增设置项" "New settings added"): $added"
fi
chmod 0600 "$CONF_FILE"

# --- Migration from the old module ---------------------------------------------
migrate_state() {
  local src='' f
  if [ -s "$STATE_FILE" ]; then
    ui_print "- $(t '已有登录状态，保持不变' 'Existing login state kept')"
    return 0
  fi
  [ -e "$DATA_DIR/.no-migrate" ] && return 0
  for f in $OLD_STATE_FILES; do
    [ -s "$f" ] || continue
    if [ -z "$src" ] || [ "$f" -nt "$src" ]; then src=$f; fi
  done
  [ -n "$src" ] || return 0
  mkdir -p "$DATA_DIR/migration"
  if cp -f "$src" "$STATE_FILE"; then
    chmod 0600 "$STATE_FILE"
    cp -f "$src" "$DATA_DIR/migration/tailscaled.state.orig"
    chmod 0600 "$DATA_DIR/migration/tailscaled.state.orig"
    echo "from=$src at=$(date '+%Y-%m-%d %H:%M:%S')" > "$DATA_DIR/migration/info"
    ui_print "- $(t '已迁移旧模块的登录状态：节点身份和 100.x 地址保持不变' 'Migrated the old login state: same node, same 100.x address')"
  else
    ui_print "! $(t '复制旧登录状态失败，重启后需要重新登录' 'Could not copy the old state; you will need to log in again')"
  fi
}

retire_old_modules() {
  local id d f
  for id in $OLD_MODULES; do
    d=$ADB/modules/$id
    [ -d "$d" ] || continue
    [ -e "$d/remove" ] || touch "$d/remove"
    ui_print "- $(t "旧模块 $id 将在重启后移除" "Old module $id will be removed on reboot")"
  done
  for f in $OLD_GENERAL_SCRIPTS; do
    [ -f "$f" ] || continue
    mkdir -p "$DATA_DIR/migration"
    mv -f "$f" "$DATA_DIR/migration/" && ui_print "- $(t '已停用旧的开机脚本' 'Disabled the old boot script'): $f"
  done
}

migrate_state
retire_old_modules

# --- Permissions --------------------------------------------------------------
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755
set_perm_recursive "$MODPATH/scripts" 0 0 0755 0755
set_perm_recursive "$MODPATH/system/bin" 0 2000 0755 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755

ui_print " "
ui_print "- $(t '重启后生效。之后可以：' 'Reboot to finish. Afterwards:')"
ui_print "    · $(t 'KernelSU/APatch：在模块列表打开 WebUI' 'KernelSU/APatch: open the WebUI from the module list')"
ui_print "    · $(t 'Magisk：点模块卡片上的「操作」按钮' 'Magisk: tap the module'"'"'s Action button')"
ui_print "    · $(t '终端：su -c tsctl status' 'Terminal: su -c tsctl status')"
ui_print " "
