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
| 计算器 | `com.coloros.calculator` | 17.2.14 | 原版 + FlexibleWindowManager 桩（修复房贷计算器「贷款期限」崩溃） |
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

### 2026-12-21
- **计算器**：修复房贷计算器点「贷款期限」崩溃。点选期限会弹 COUI 选择器对话框，COUIAlertDialogMaxLinearLayout.onAttachedToWindow → UIUtil.isInFreeFormModeWindowMode() 引用 ColorOS 私有类 com.oplus.flexiblewindow.FlexibleWindowManager，LineageOS 无此类 → NoClassDefFoundError 崩溃。处理：把 FlexibleWindowManager 桩类（getFlexibleWindowState 返回 0、isInPocketStudio/isSupportPocketStudio 返回 false 等）以 classes3.dex 注入计算器 APK 后重新签名。实测期限选择器可正常弹出、滚动并确定（30 年 ↔ 3 年），无崩溃。注意：新版签名与原安装版不同，需先卸载旧版再安装（计算器历史记录会清空）。

### 2026-12-13
- **时钟**：修复「铃声选不了」。根因是 `j7.c.a()` 把 `RINGTONE_PICKER` 的 `setPackage` 钉死成 `com.android.settings`，而 AOSP 的设置应用里没有 `RingtonePickerActivity`，Activity 启动即返回。同时 `com.oplus.clock.common.utils.f.c()` 用 `OplusBuild.getOplusOSVERSION() >= 22` 判断是否使用标准 action，桩类返回 17 导致走了私有 action `oppo.intent.action.ACTION_MUSIC_SELECT`（AOSP 无人处理）。两处均已修正：`f.c()` 恒 true + 去掉 `setPackage`，现在正确解析到 `com.android.soundpicker/.RingtonePickerActivity`，铃声列表正常。
---

## 一键安装

从 Release 下载**全部附件**到同一目录，然后：

```bash
chmod +x install.sh
./install.sh              # 装 APK + 配置白名单/权限
./install.sh --apps-only  # 只装 APK
./install.sh --perms-only # 只配权限（APK 已装好）
./install.sh --uninstall  # 全部卸载
```

脚本会处理：Play 保护拦截（自动开关 `verifier_verify_adb_installs`）、签名冲突（自动卸载原厂版重装）、电池白名单、appops、天气定位权限，并在检测到 `org.lineageos.etar` 仍启用时提示你禁用它。

---

## 附录：替代原生应用的建议

原厂应用移植有边界，下面这些是踩过坑之后的实际建议。

### 短信

| 应用 | 包名 | 说明 |
| --- | --- | --- |
| **Fossify Messages** | `org.fossify.messages` | 推荐。开源、无广告、无联网、约 7 MB、支持双卡，界面 Material 3。F-Droid/Play 均可下 |
| Google Messages | `com.google.android.apps.messaging` | 官方维护，功能最全；但 RCS 在中国大陆不可用，实际只能发普通短信 |
| Textra SMS | `com.textra` | 高度可定制、启动快；闭源，免费版有广告 |
| LineageOS 信息 | `com.android.messaging` | 系统自带，确保可用性的兜底 |

设置默认短信应用：

```bash
adb shell cmd role add-role-holder android.app.role.SMS org.fossify.messages
# 查看当前持有者
adb shell cmd role get-role-holders android.app.role.SMS
```

### 拨号 / 联系人

| 应用 | 包名 | 说明 |
| --- | --- | --- |
| Google 电话 | `com.google.android.dialer` | T9、双卡、通话记录合并、中文完善；来电识别库不覆盖中国大陆号码 |
| **Fossify Phone** | `org.fossify.phone` | 开源、纯本地、约 5 MB，与 Fossify Messages 同风格 |
| Koler | `com.chooloo.www.callmanager` | 开源，手势接听/挂断，界面漂亮；维护频率低 |
| Truecaller | `com.truecaller` | 国内号码识别率最高，但需注册并上传通讯录，广告多 |
| Google 联系人 | `com.google.android.contacts` | 云同步、合并重复联系人 |
| **Fossify Contacts** | `org.fossify.contacts` | 开源，本地存储，支持 vCard 导入导出 |

```bash
adb shell cmd role add-role-holder android.app.role.DIALER org.fossify.phone
```

**重要限制**：通话中界面（InCallUI）由系统 `TelecomService` 控制，只有持有 `IN_CALL_SERVICE` 权限的系统应用能接管。第三方拨号器只能替换「拨号盘 / 通话记录 / 联系人」，接通后仍会回到系统界面。要彻底替换只能把应用放入 `/system/priv-app`。

### 为什么这几个 ColorOS 应用没能移植成功

| 应用 | 阻塞原因 | 结论 |
| --- | --- | --- |
| ColorOS 短信 `com.android.mms` | 判 SIM 卡用 `TelephonyManager.getUiccCardsInfo()`，需要 `READ_PRIVILEGED_PHONE_STATE`（signature\|privileged）；`UiccCardInfo` 无公开构造器，无法伪造 | 补桩后能启动、能看列表，**发送必失败**。除非做成系统应用 |
| ColorOS 电话 `com.android.contacts` | 与 AOSP 的 `com.android.contacts` **包名冲突**；系统应用无法被 `pm uninstall --user 0` 删除（需 root）；签名不同无法覆盖安装 | 需改包名重打包（全局字符串替换，7 个 dex），且其内部可能校验自身身份 |
| ColorOS 文档阅读器 `andes.oplus.documentsreader` | 启动白屏，依赖 `FlexibleWindowManager` 与 DRS SDK（OPPO 数据服务，`com.heytap.msp.okipc`）取列表 | 只能显示空壳，在线阅读依赖 OPPO 云服务 |

### 移植通用方法论

ColorOS 应用在本套 ROM 上的崩溃几乎都是同一个模式：**代码引用了 ColorOS 私有框架类，类不存在时整个类校验失败，抛 `NoClassDefFoundError`**。处理方式二选一：

1. **补桩**——`javac --release 8` 编译同名空实现类 → `d8` 打成 dex → 塞进 APK 的 `classesN.dex` → 重签名
2. **改 smali**——`baksmali` 反汇编目标类，把调用私有 API 的方法体改成常量返回 → `smali` 重新汇编替换对应 dex

几个实战细节：

- `return v0` 在 smali 里必须编码为 `0x000F`（`11x` 格式），写成 `0x0F00` 会被 ART 当成数据表，触发 `VerifyError`
- 改 dex 时**不能把 `tries_size` 置 0**，否则整个 dex 被 ART 拒绝，表现为该类所有类都 `ClassNotFoundException`
- 重打包 APK 时要保持每个 zip 条目的 `compress_type`（尤其 `resources.arsc` 必须是 STORED），否则安装失败
- 补 `OplusBuild.getOplusOSVERSION()` 之类版本号时要注意：**返回值会参与功能分支**（本次时钟铃声就是因为它返回 17 < 22 而走了私有 action）
---

## 附赠：Niagara Launcher 数字串修复补丁

### 症状

Niagara Launcher（`bitpit.launcher`）在安装/卸载应用或开机扫描后，桌面上会冒出一整块几百位的数字，代替应用名。重启不自愈，清缓存能好但过一阵复发。

### 根因

Niagara 会在 PackageManager 刷新应用列表时读取应用名（`PackageItemInfo.loadLabel()`），偶尔拿到的 `CharSequence` 是被污染的垃圾数据。它的原代码只判断了「是否为空」，没有校验内容，于是垃圾既被渲染到桌面，也被写进了缓存数据库。

### 补丁内容

新增 `com.fix.LabelFix`（注入为 `classes4.dex`），在 `b/TguEdrlkF4VQ.smali` 的 `loadLabel → toString` 之后插入校验：

```java
public static CharSequence c(CharSequence label) {
    if (label == null) return "";
    String s = label.toString().trim();
    if (s.isEmpty()) return "";
    if (s.length() > 40) return "";                 // 几百位数字串
    int digits = 0;
    for (int i = 0; i < s.length(); i++)
        if (s.charAt(i) >= '0' && s.charAt(i) <= '9') digits++;
    if (s.length() > 12 && digits * 100 > s.length() * 85) return "";
    return s;
}
```

非法值返回空串，触发 Niagara 自带的「label 为空则回退包名」分支。合法应用名不受影响。

### 安装

```bash
adb install -r Niagara-Launcher-1.16.41-label-fix.apk
```

**注意签名**：这个补丁版用标准 debug 证书签名。如果你的原版也是 debug 证书重签的（多数「Pro 版」如此），可以直接 `-r` 覆盖安装，**设置全部保留**。若签名不同会报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`，此时只能先卸载（会丢设置，请先在桌面设置里导出备份）。

### 回滚

保留原始 APK，同样用 `-r` 覆盖即可恢复。

### 不刷补丁的替代方案

仓库里的 `fix-launcher.sh` 用 `pm trim-caches` 清掉 Niagara 的缓存索引，**不丢设置**，但属于事后修复，复发时需再跑一次。

### 遗留

Niagara 还有一处 label 读取点（`classes.dex` 的 `b/NgQmDjZKWXEd298yEef7.kesjefDTvu()`），这次未打补丁 —— 该 dex 重新汇编时 smali 2.5.2 在 `Lb/NxwkktgWgDoHZPsUQxxoQC5;-><init>` 上报错（超大方法，与补丁无关）。实测主列表路径补上后症状消失，若日后复发需用 dexlib2 直接改字节码绕开 smali。
---

## 附赠：Grace Launcher（推荐替代 Niagara）

`Grace-Launcher-1.3.1.apk` — 自由开源的列表式桌面，F-Droid 官方仓库原版，无破解残留、无广告、无跟踪。

| 项 | 值 |
| --- | --- |
| 包名 | `com.galaxyrio.gracelauncher` |
| 版本 | 1.3.1 (versionCode 18) |
| 大小 | 12,062,226 字节 |
| 来源 | `https://f-droid.org/repo/com.galaxyrio.gracelauncher_18.apk` |
| minSdk | 28（Android 9） |

### 安装

```bash
adb install -r -g Grace-Launcher-1.3.1.apk
adb shell cmd role add-role-holder android.app.role.HOME com.galaxyrio.gracelauncher
```

不需要设为默认也能先试：启动后点设置页底部「直接进入桌面而不设置为默认启动器」。

### 特点

- 主屏是垂直应用列表 + 右侧字母索引，和 Niagara 同一思路但更接近 Material You
- 顶部显示时钟、日期、电量、节日倒计时
- 集成日程、通知、音乐控制（设置 → 效率）
- 设置里自带 **备份与恢复**，换桌面或重装可直接还原
- 完全开源，不存在 Niagara 那个「788 位数字串」的破解残留问题

### 为什么换掉 Niagara

`bitpit.launcher` 的 Pro 版是破解重签的，列表头部会渲染一段固定的 788 位数字（`header_text_view` 控件），来源不在 APK 资源里，是运行时算出来的，无法通过补丁消除。只能用「装一个应用触发 PACKAGE_ADDED 重建列表」的办法临时清掉。换成 Grace Launcher 后此问题不再存在。