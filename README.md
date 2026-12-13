# ColorOS 17 应用移植包（LineageOS / 非 ColorOS 设备可用）

从 ColorOS 17.0.0.156 CN（PEDM00）OTA 提取，或在原版基础上打补丁，使其能在缺少 `com.oplus.*` 框架的 AOSP 系 ROM（测试机型：Redmi 22081212C / diting，LineageOS 24 / Android 17）上运行。

全部 APK 均**重新签名为 debug 证书**（除应用商店为原厂签名未改动），因此安装前需先卸载同包名的官方版本。

## 安装

```bash
# 关闭 Play 保护校验（可选，避免 INSTALL_FAILED_VERIFICATION_FAILURE）
adb shell settings put global verifier_verify_adb_installs 0

adb install -r -d -g -t --skip-verification <apk>

adb shell settings delete global verifier_verify_adb_installs
```

`-g` 会自动授予运行时权限；`-t` 允许 test-only 包；`--skip-verification` 跳过 Play 保护。

## 清单

| 应用 | 包名 | 版本 | 说明 |
| --- | --- | --- | --- |
| 应用商店 | `com.heytap.market` | 26.8.60_CN | **原厂签名，未改动**。从 `my_stock` 分区 `priv-app/KeKeMarket/` 提取。浏览/下载/安装可用（走系统安装器），登录欢太账号不可用。 |
| 天气 | `com.coloros.weather2` | 17.6.4 | 抑制「天气服务已停用」弹窗；服务状态 getter 恒为已启用 |
| 天气服务 | `com.coloros.weather.service` | 17.6.4 | 签名校验放行 + 隐私态恒为已同意 |
| 时钟 | `com.coloros.alarmclock` | 17.6.70 | 24 个 OPPO 框架桩类 + 强制全屏闹钟提醒 + 铃声选择修复 |
| 日历 | `com.coloros.calendar` | 17.3.50 | OSense 资源调度桩 + 前台服务修复（否则点通知闪退） |
| 计算器 | `com.coloros.calculator` | 17.2.14 | 原版，可直接运行 |
| 指南针 | `com.coloros.compass2` | 17.3.12 | + FlexibleWindowManager 桩 |
| 文件管理 | `com.coloros.filemanager` | 17.9.12 | 原版 |
| 便签 | `com.coloros.note` | 17.0.20 | 原版 |
| 文档阅读器 | `andes.oplus.documentsreader` | 17.1.26 | 原版 |

## 安装后必须做的稳定性配置

非 ColorOS 系统会激进清理后台，闹钟/日历/天气提醒会失效，需要加白名单：

```bash
for p in com.coloros.weather2 com.coloros.weather.service com.coloros.alarmclock com.coloros.calendar; do
  adb shell cmd deviceidle whitelist +$p
  adb shell cmd appops set $p RUN_IN_BACKGROUND allow
  adb shell cmd appops set $p RUN_ANY_IN_BACKGROUND allow
  adb shell cmd appops set $p WAKE_LOCK allow
  adb shell cmd appops set $p POST_NOTIFICATION allow
done

# 天气定位
adb shell pm grant com.coloros.weather2 android.permission.ACCESS_FINE_LOCATION
adb shell pm grant com.coloros.weather2 android.permission.ACCESS_COARSE_LOCATION
adb shell pm grant com.coloros.weather2 android.permission.ACCESS_BACKGROUND_LOCATION
adb shell pm grant com.coloros.weather.service android.permission.ACCESS_FINE_LOCATION
adb shell pm grant com.coloros.weather.service android.permission.ACCESS_COARSE_LOCATION
adb shell pm grant com.coloros.weather.service android.permission.ACCESS_BACKGROUND_LOCATION

# 日历后台弹提醒需要
adb shell cmd appops set com.coloros.calendar SYSTEM_ALERT_WINDOW allow
```

## 已知限制

- **日历**：若系统自带其他日历（如 LineageOS 的 `org.lineageos.etar`）已启用，会与 ColorOS 日历争抢同一个 `calendar_alerts` 状态，导致 ColorOS 日历不弹提醒。需停用自带日历：`adb shell pm disable-user --user 0 org.lineageos.etar`
- **应用商店**：CN 版需要欢太账号登录才能下载部分内容；免登录可下载免费应用，安装走系统安装器（无静默安装能力）。
- **首次启动**：每个应用都会弹隐私协议，必须点「同意并使用」才能进主界面（天气弹两次）。
- 所有补丁版 APK 使用 debug 证书签名，与原厂签名不同，覆盖安装前必须先 `pm uninstall` 原版。

## 补丁思路（供参考）

这三个应用的崩溃都源于同一个模式：代码里引用了 ColorOS 私有框架类，类不存在时整个方法/类校验失败，抛 `NoClassDefFoundError`。处理方式是二选一：

1. **补桩**：用 `javac --release 8` 编译同名空实现类，`d8` 打成 dex，塞进 APK 的 `classesN.dex`，重签名。
2. **改 smali**：baksmali 反汇编目标类，把调用私有 API 的方法体改成常量返回，smali 重新汇编后替换对应 dex。

时钟的 `AlarmService.I()` 被改成恒 `true`，强制走全屏提醒而不是 OPPO 悬浮窗；日历的 `CalendarServiceCompat.h/i()` 注释掉了 `startForeground` 调用并把 `startForegroundService` 改成 `startService`，绕开「前台服务通知缺图标」导致的 `ForegroundServiceDidNotStartInTimeException`。

## 校验

```bash
sha256sum -c SHA256SUMS.txt
```

## 更新记录

### 2026-12-13
- **时钟**：修复「铃声选不了」。根因是 `j7.c.a()` 把 `RINGTONE_PICKER` 的 `setPackage` 钉死成 `com.android.settings`，而 AOSP 的设置应用里没有 `RingtonePickerActivity`，Activity 启动即返回。同时 `com.oplus.clock.common.utils.f.c()` 用 `OplusBuild.getOplusOSVERSION() >= 22` 判断是否使用标准 action，桩类返回 17 导致走了私有 action `oppo.intent.action.ACTION_MUSIC_SELECT`（AOSP 无人处理）。两处均已修正：`f.c()` 恒 true + 去掉 `setPackage`，现在正确解析到 `com.android.soundpicker/.RingtonePickerActivity`，铃声列表正常。