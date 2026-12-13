#!/usr/bin/env bash
#
# 修复 Niagara Launcher「桌面显示成一长串数字」的问题 —— 不丢设置
#
# 背景
#   Niagara 会把 PackageManager 返回的应用名（label）缓存进数据库。当某个应用
#   在 PackageManager 刷新时返回异常 label（例如某个系统应用正在崩溃），
#   Niagara 会把内存里的垃圾数据当成应用名存下来，桌面上就出现几百位的数字串。
#   缓存写进数据库后重启也不会自愈。
#
# 修复原理
#   pm trim-caches 只清理 cache/ 目录，不碰 data/，正好能清掉 Niagara 缓存的那份
#   应用名索引，而收藏、排序、主题、壁纸全部保留。
#
# 用法
#   ./fix-launcher.sh            # 修复 Niagara（不丢设置）
#   ./fix-launcher.sh --package org.example.launcher   # 修复别的桌面
#
set -uo pipefail

ADB="${ADB:-adb}"
LAUNCHER="bitpit.launcher"

for arg in "$@"; do
  case "$arg" in
    --package) shift; LAUNCHER="${1:-bitpit.launcher}" ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
  esac
done

if ! "$ADB" get-state >/dev/null 2>&1; then
  echo "[x] 没有检测到设备，请插好 USB 并允许 USB 调试" >&2
  exit 1
fi

echo "[*] 目标桌面: $LAUNCHER"

echo "[*] 清理应用缓存（不影响数据）…"
"$ADB" shell pm trim-caches 100G >/dev/null 2>&1 || true

echo "[*] 重启桌面…"
"$ADB" shell am force-stop "$LAUNCHER" >/dev/null 2>&1
"$ADB" shell input keyevent KEYCODE_HOME >/dev/null 2>&1

sleep 4
echo "[+] 完成。请查看桌面是否已恢复正常应用名。"
echo
echo "如果仍然是一串数字，说明垃圾数据已经写进数据库，只能清数据（会丢设置）："
echo "    $ADB shell pm clear $LAUNCHER"
echo "清之前建议先在桌面设置里导出备份，清完再导入。"
