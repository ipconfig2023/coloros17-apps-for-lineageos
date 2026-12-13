#!/usr/bin/env bash
#
# ColorOS 17 apps for AOSP-based ROMs (LineageOS / Android 13+) — 一键安装脚本
#
# 用法:
#   ./install.sh                # 安装本目录下所有 APK，并配置白名单/权限
#   ./install.sh --apps-only    # 只装 APK，不配置权限与白名单
#   ./install.sh --perms-only   # 只配置权限与白名单（APK 已装好时用）
#   ./install.sh --uninstall    # 卸载本脚本管理的所有包
#
# 依赖: adb（platform-tools）在 PATH 中，或设置 ADB=/path/to/adb
# 建议: 先「设置 → 系统 → 开发者选项」打开 USB 调试，并允许本机授权
#
set -uo pipefail

ADB="${ADB:-adb}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APPS_ONLY=0
PERMS_ONLY=0
UNINSTALL=0
for arg in "$@"; do
  case "$arg" in
    --apps-only)  APPS_ONLY=1 ;;
    --perms-only) PERMS_ONLY=1 ;;
    --uninstall)  UNINSTALL=1 ;;
    -h|--help)    sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "未知参数: $arg"; exit 1 ;;
  esac
done

# ---------------------------------------------------------------- 辅助函数
info()  { printf '\033[36m[*]\033[0m %s\n' "$*"; }
ok()    { printf '\033[32m[+]\033[0m %s\n' "$*"; }
warn()  { printf '\033[33m[!]\033[0m %s\n' "$*"; }
fail()  { printf '\033[31m[x]\033[0m %s\n' "$*"; }

need_device() {
  if ! "$ADB" get-state >/dev/null 2>&1; then
    fail "没有检测到设备。请插好 USB、打开 USB 调试，并允许本机授权。"
    echo "  当前设备列表:"; "$ADB" devices
    exit 1
  fi
  local model sdk
  model="$("$ADB" shell getprop ro.product.model 2>/dev/null | tr -d '\r')"
  sdk="$("$ADB" shell getprop ro.build.version.sdk 2>/dev/null | tr -d '\r')"
  info "设备: ${model:-未知}  (SDK ${sdk:-?})"
  if [ -n "${sdk:-}" ] && [ "$sdk" -lt 30 ] 2>/dev/null; then
    warn "本套 APK 目标 SDK 为 36，低于 Android 11 的机型可能无法安装。"
  fi
}

# 安装单个 APK；签名冲突时自动卸载后重装
install_apk() {
  local apk="$1" pkg="$2" out
  info "安装 $(basename "$apk")"
  # 关闭 Play 保护校验，装完恢复
  "$ADB" shell settings put global verifier_verify_adb_installs 0 >/dev/null 2>&1
  out="$("$ADB" install -r -d -g -t --skip-verification "$apk" 2>&1)"
  if echo "$out" | grep -qi "Success"; then
    ok "$pkg 安装成功"
  elif echo "$out" | grep -qi "INSTALL_FAILED_UPDATE_INCOMPATIBLE\|signatures do not match"; then
    warn "$pkg 已存在但是原厂签名，先卸载再装（应用数据会丢失）"
    "$ADB" uninstall "$pkg" >/dev/null 2>&1
    out="$("$ADB" install -r -d -g -t --skip-verification "$apk" 2>&1)"
    if echo "$out" | grep -qi "Success"; then ok "$pkg 重装成功"; else fail "$pkg 安装失败: $out"; fi
  elif echo "$out" | grep -qi "INSTALL_FAILED_VERIFICATION_FAILURE"; then
    warn "$pkg 被 Play 保护拦截，重试一次"
    out="$("$ADB" install -r -d -g -t --skip-verification "$apk" 2>&1)"
    if echo "$out" | grep -qi "Success"; then ok "$pkg 安装成功"; else fail "$pkg 安装失败: $out"; fi
  else
    fail "$pkg 安装失败: $out"
  fi
  "$ADB" shell settings delete global verifier_verify_adb_installs >/dev/null 2>&1
}

# ---------------------------------------------------------------- 包清单
# 顺序：先服务类，后应用类
PKG_WEATHER_SVC="com.coloros.weather.service"
PKG_WEATHER="com.coloros.weather2"
PKG_CLOCK="com.coloros.alarmclock"
PKG_CALENDAR="com.coloros.calendar"
PKG_CALC="com.coloros.calculator"
PKG_COMPASS="com.coloros.compass2"
PKG_FILES="com.coloros.filemanager"
PKG_NOTES="com.coloros.note"
PKG_DOCS="andes.oplus.documentsreader"
PKG_MARKET="com.heytap.market"

ALL_PKGS=(
  "$PKG_WEATHER_SVC" "$PKG_WEATHER" "$PKG_CLOCK" "$PKG_CALENDAR"
  "$PKG_CALC" "$PKG_COMPASS" "$PKG_FILES" "$PKG_NOTES" "$PKG_DOCS" "$PKG_MARKET"
)

# APK 文件名 -> 包名
declare -A APK_MAP=(
  ["ColorOS17-WeatherService-17.6.4-patched.apk"]="$PKG_WEATHER_SVC"
  ["ColorOS17-Weather-17.6.4-patched.apk"]="$PKG_WEATHER"
  ["ColorOS17-Clock-17.6.70-patched.apk"]="$PKG_CLOCK"
  ["ColorOS17-Calendar-17.3.50-patched.apk"]="$PKG_CALENDAR"
  ["ColorOS17-Calculator-17.2.14.apk"]="$PKG_CALC"
  ["ColorOS17-Compass-17.3.12-patched.apk"]="$PKG_COMPASS"
  ["ColorOS17-FileManager-17.9.12.apk"]="$PKG_FILES"
  ["ColorOS17-Notes-17.0.20.apk"]="$PKG_NOTES"
  ["ColorOS17-Documents-17.1.26.apk"]="$PKG_DOCS"
  ["ColorOS17-AppMarket-26.8.60-CN.apk"]="$PKG_MARKET"
)

need_device

# ---------------------------------------------------------------- 卸载模式
if [ "$UNINSTALL" -eq 1 ]; then
  info "卸载本套应用"
  for p in "${ALL_PKGS[@]}"; do
    if "$ADB" shell pm path "$p" >/dev/null 2>&1 && [ -n "$("$ADB" shell pm path "$p" 2>/dev/null)" ]; then
      "$ADB" uninstall "$p" >/dev/null 2>&1 && ok "已卸载 $p" || warn "卸载失败 $p"
    fi
  done
  exit 0
fi

# ---------------------------------------------------------------- 安装 APK
if [ "$PERMS_ONLY" -eq 0 ]; then
  info "开始安装 APK（目录: $SCRIPT_DIR）"
  found=0
  for apk_name in "${!APK_MAP[@]}"; do
    apk="$SCRIPT_DIR/$apk_name"
    [ -f "$apk" ] || continue
    found=$((found+1))
    install_apk "$apk" "${APK_MAP[$apk_name]}"
  done
  if [ "$found" -eq 0 ]; then
    fail "目录里没找到任何 APK。请把脚本和 APK 放在同一目录（从 Release 下载全部附件即可）。"
    exit 1
  fi
  ok "APK 安装阶段完成（共 $found 个）"
fi

if [ "$APPS_ONLY" -eq 1 ]; then
  info "--apps-only：跳过权限与白名单配置"
  exit 0
fi

# ---------------------------------------------------------------- 白名单 / appops
info "配置电池白名单与后台权限（防系统杀后台，闹钟/提醒才可靠）"
BG_PKGS=("$PKG_WEATHER" "$PKG_WEATHER_SVC" "$PKG_CLOCK" "$PKG_CALENDAR")
for p in "${BG_PKGS[@]}"; do
  "$ADB" shell cmd deviceidle whitelist "+$p" >/dev/null 2>&1
  for op in RUN_IN_BACKGROUND RUN_ANY_IN_BACKGROUND WAKE_LOCK POST_NOTIFICATION; do
    "$ADB" shell cmd appops set "$p" "$op" allow >/dev/null 2>&1
  done
  ok "$p 已加入白名单"
done

# 日历需要能在后台拉前台服务弹提醒
"$ADB" shell cmd appops set "$PKG_CALENDAR" SYSTEM_ALERT_WINDOW allow >/dev/null 2>&1
# 天气服务出通知（部分机型默认 ignore，会导致天气预警不提醒）
"$ADB" shell cmd appops set "$PKG_WEATHER_SVC" SYSTEM_ALERT_WINDOW allow >/dev/null 2>&1
ok "日历/天气服务 已放开后台弹窗"

# ---------------------------------------------------------------- 天气定位权限
info "授予天气定位权限"
for p in "$PKG_WEATHER" "$PKG_WEATHER_SVC"; do
  for perm in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION ACCESS_BACKGROUND_LOCATION; do
    "$ADB" shell pm grant "$p" "android.permission.$perm" >/dev/null 2>&1
  done
  ok "$p 定位权限已授予"
done

# ---------------------------------------------------------------- 日历互斥提示
if "$ADB" shell pm list packages 2>/dev/null | grep -q "org.lineageos.etar"; then
  etar_disabled="$("$ADB" shell pm list packages -d 2>/dev/null | grep -c "org.lineageos.etar")"
  if [ "${etar_disabled:-0}" -eq 0 ]; then
    warn "检测到 LineageOS 自带日历 org.lineageos.etar 仍启用。"
    warn "它会和 ColorOS 日历抢同一个 alert 状态，导致后者不弹提醒。"
    warn "如需要 ColorOS 日历提醒，请执行:"
    echo "      $ADB shell pm disable-user --user 0 org.lineageos.etar"
  fi
fi

# ---------------------------------------------------------------- 完成
echo
ok "全部完成。"
cat <<EOF

后续手动操作:
  1. 首次打开每个应用都会弹隐私协议，需点「同意并使用」才能进主界面
     （天气会弹两次：基础功能 + 位置共享）
  2. 应用商店 com.heytap.market 为 CN 版，免登录可下载免费应用，
     安装走系统安装器（每次需确认）。登录欢太账号需要 OPPO 账号体系，本 ROM 不支持。
  3. 如果天气一直显示国外城市，说明网络定位用了代理出口 IP：
     把系统 Wi-Fi 的代理/路由器的全局代理关掉，或直接手动选城市。

卸载全部:
  ./install.sh --uninstall
EOF
