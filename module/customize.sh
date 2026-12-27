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
# shellcheck source=module/scripts/migration.sh
. "$MODPATH/scripts/migration.sh"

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
if ! mv -f "$MODPATH/bin/$ARCH/tailscale" "$MODPATH/bin/$ARCH/tailscaled" "$MODPATH/bin/" ||
  ! printf '%s\n' "$ARCH" > "$MODPATH/bin/ARCH"; then
  abort "! Could not install the $ARCH binaries"
fi
for d in "$MODPATH"/bin/*/; do
  [ -d "$d" ] && rm -rf "$d"
done
ui_print "- $(t '架构' 'Architecture'): $ARCH"

# --- Data directory and settings -----------------------------------------------
ensure_dirs || abort "! Could not prepare the module data directory"
# Share the lock with tsctl. Stage the entire file before replacing it, even
# when the last line of a hand-edited settings.conf has no terminating LF.
install_settings() (
  local defaults="$MODPATH/defaults/settings.conf" stage
  exec 5>> "$CONF_DIR/settings.lock" || return 1
  flock 5 || return 1
  if [ ! -e "$CONF_FILE" ]; then
    copy_checked "$defaults" "$CONF_FILE" || return 1
    ui_print "- $(t '已创建默认配置' 'Created default settings'): $CONF_FILE"
    return
  fi
  [ -f "$CONF_FILE" ] && [ -s "$defaults" ] || return 1
  stage=$(mktemp "$CONF_DIR/settings.XXXXXX") || return 1
  trap 'rm -f "$stage"' EXIT
  awk -F= '
    FILENAME == ARGV[1] { print; seen[$1] = 1; next }
    /^[A-Z][A-Z0-9_]*=/ && !seen[$1] { print }
  ' "$CONF_FILE" "$defaults" > "$stage" && [ -s "$stage" ] &&
    chmod 0600 "$stage" && mv -f "$stage" "$CONF_FILE" || return 1
  ui_print "- $(t '保留现有配置' 'Kept existing settings')"
)
install_settings || abort "! $(t '无法安全写入模块配置' 'Could not safely write the module settings')"

# --- Migration from the old module ---------------------------------------------
stage_migration || abort "! $(t '无法安全暂存迁移。请检查旧状态文件和待移除标记。' 'Could not stage migration. Check the legacy state file and any pending removal.')"
if migration_pending; then
  ui_print "- $(t '已暂存迁移，重启仍使用旧模块。准备切换时请参阅 README。' 'Migration staged. Reboot keeps the old module active. See the README when ready to switch.')"
fi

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
