#!/system/bin/sh
# Tailscale XIO - the root manager's "Action" button.
# Shows the current status and opens the WebUI. KernelSU and APatch have a
# built-in WebUI; on Magisk it opens in WebUI X or KsuWebUIStandalone.
MODDIR=${0%/*}
TSCTL="/system/bin/sh $MODDIR/scripts/tsctl"

zh() {
  case "$(getprop persist.sys.locale)$(getprop ro.product.locale)" in zh*) return 0 ;; esac
  return 1
}
say() { if zh; then echo "$1"; else echo "$2"; fi; }

$TSCTL status
echo

if [ "$KSU" = true ] || [ "$APATCH" = true ]; then
  say "- 图形界面：在模块列表里点本模块的 WebUI" "- GUI: tap this module's WebUI entry in the module list"
  exit 0
fi

app=$($TSCTL webui 2> /dev/null)
if [ -n "$app" ]; then
  say "- 已在 $app 中打开 WebUI" "- Opened the WebUI in $app"
  exit 0
fi

say "! 没有找到 WebUI 宿主 App。Magisk 本身不显示模块网页界面，" "! No WebUI app found. Magisk cannot show module web pages itself;"
say "  请安装 WebUI X 或 KsuWebUIStandalone 后再点一次「操作」。" "  install WebUI X or KsuWebUIStandalone, then tap Action again."
say "  正在打开 WebUI X 的下载页..." "  Opening the WebUI X download page..."
sleep 2
am start -a android.intent.action.VIEW -d "https://github.com/MMRLApp/WebUI-X-Portable/releases" > /dev/null 2>&1
