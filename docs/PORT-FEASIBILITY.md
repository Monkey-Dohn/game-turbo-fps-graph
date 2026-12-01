# oldgameturbo 整包替换：崩溃点修复方案

> ## ⚠️ 本文结论已被推翻，不要按本文执行
>
> **2026-12-01 01:00 复查结论见 [`OM-SETTINGS-TRACE.md`](OM-SETTINGS-TRACE.md)，本文 §1 与 §4 的判断是错误的。**
>
> 三处硬错误：
>
> 1. **崩溃点不在 Application 里**。栈在 `LoadedApk.makeApplicationInner:1759`
>    → `NetworkSecurityConfigProvider.handleNewApplication`，
>    `com.miui.securitycenter.Application` 的构造与 `onCreate` **根本没执行**。
>    所以在 Application 里包 try-catch（本文 A-2）**从原理上救不了**。
> 2. **`om_settings` 不是框架 API，也不是云配置**。它是 APK 自己的 XML 资源
>    （`xml/om_settings` → `res/_R2.xml`，根标签 `<PreferenceScreen>`）。
>    本文「去 dex 里搜 om_settings」的方法论本身是错的——资源名住在 `resources.arsc`，
>    dex 里搜不到；`miui-framework.jar` 里那次命中只是同名巧合。
> 3. **真病因是「manifest 与资源表不同源」**：
>
>    | 资源 ID | 12.3.5 | 13.6.5 |
>    |---|---|---|
>    | `0x7f150045` | `xml/network_security_config`（合法） | `xml/m_settings_privacy` |
>    | `0x7f15004a` | `xml/om_settings`（PreferenceScreen） | `xml/network_security_config`（合法） |
>
>    旧版 manifest 的 NSWC = `0x7f150045`，新版 = `0x7f15004a`。
>    崩溃现场用的是**新版 manifest + 旧版资源表**，所以框架拿 `0x7f15004a`
>    去旧表里查，解出 `om_settings`，根标签 `<PreferenceScreen>` 不等于
>    `<network-security-config>` → `XmlPullParserException` → 硬失败。
>
>    **两个完整 APK 各自都自洽（已逐一验证），都不可能单独产生这个错误。**
>
> **正确的下一步**不是改 smali、不是预置配置、不是全表重映射，而是
> **做一次干净的判别实验**：彻底清脏状态后只挂旧 securitycenter，看是否还崩。
> 详见 `OM-SETTINGS-TRACE.md` §5。
>
> 本文以下内容保留作为"错误排查路径"的存档，**不要照做**。

---

> 目标：把 `oldgameturbo`（securitycenter 12.3.5 / securityadd 9.12.03 / securitycore 3.2.7，
> 全部 Android 15 构建）挂到 HyperOS 4 / Android 17 上并让它能启动。
>
> 本文只给方案与证据，不含执行。执行方需自行承担循环崩溃风险。
> 回滚手段：Magisk 模块 `disable` 标记 + TWRP。

---

## 0. 已确认的事实（2026-12-01 静态取证）

| 项 | 结论 | 证据 |
|---|---|---|
| 三个 APK 签名 | **与设备一致**（MIUI 平台签名 `c9009d01…`） | `apksigner verify --print-certs` |
| 三个 APK targetSdk | 35（Android 15） | `aapt2 dump badging` |
| 设备 | HyperOS 4.0.5.0 / Android 17 / SDK 37 | `getprop ro.build.display.id` |
| 资源 ID 冲突 | **已确认存在** | 见 §2 |
| `om_settings` 来源 | **`/system_ext/framework/miui-framework.jar`** | 该 jar 内 `grep -ac om_settings` = 1 |
| network_security_config | **本身没问题** | `res/8GD.xml` 格式合法，两个证书 `res/sy2.crt` / `res/kpc.crt` 均为合法 PEM |

---

## 1. 崩溃点 A：`Failed to parse XML configuration from om_settings`

### 根因判断

`om_settings` **不在**旧版 APK 里（dex 全量搜索只有 `is_from_settings`、`gd_setting_group_custom_settings` 这类巧合命中），
**也不在**系统分区任何文件里（`find /system /product /system_ext /vendor /data/system -iname '*om_setting*'` 为空）。

它只出现在 **`/system_ext/framework/miui-framework.jar`**。

**结论**：旧版 `com.miui.securitycenter.Application` 在初始化时调用了 MIUI 框架里与
"om_settings" 相关的 API（读取运营/云配置 XML）。A15 时代该 API 返回的格式与 A17 不同，
旧版按 A15 的 schema 解析失败 → 抛异常 → `Unable to instantiate application` → 循环崩溃。

**这是 framework API 行为差异，不是资源或签名问题。**

### 修复方案（三档，按性价比排序）

#### A-1 定位调用点（必做前置，约 1 小时）

1. 用 apktool 反编译旧版 APK：
   ```powershell
   java -jar apktool.jar d -f -s -o sec_dec system/product/priv-app/MIUISecurityCenter/MIUISecurityCenter.apk
   ```
   `-s` 只对 decode 有效，会保留原 dex。

2. 用 baksmali 反编译 `classes2.dex`（`om_settings` 字符串在 classes2 里，但那是巧合命中，真正的 API 调用要看 `Application`）：
   ```powershell
   java -jar baksmali.jar d sec_dec/classes2.dex -o sec_smali2
   ```

3. 搜 `Application` 类的初始化路径：
   ```powershell
   Select-String -Path sec_smali2\com\miui\securitycenter\Application*.smali -Pattern "OmSetting|omSetting|ExtraSettings|MiuiSettings"
   ```

4. 找到抛异常的位置（通常是 `catch` 块里 `Log.e` + `throw`，或 XML 解析库的 `XmlPullParserException`）。

#### A-2 让解析失败不致命（成功率最高，改动最小）

**思路**：在 smali 里把 `Application.onCreate` 中读 om_settings 的那段调用包进 try-catch，失败就跳过。

**具体做法**：

1. 找到该调用（形如 `invoke-static {}, Lcom/miui/...;->getOmSettings()...` 或读 XML 的 `invoke-*`）

2. 用 smali 的异常保护包住：
   ```smali
   :try_start
   # 原来的调用
   invoke-...
   :try_end
   .catch Ljava/lang/Throwable; {:try_start .. :try_end} :catch_skip
   ...
   :catch_skip
   # 记录一条日志后跳过，继续 onCreate
   const-string v0, "FPSGraph"
   const-string v1, "om_settings parse skipped"
   invoke-static {v0, v1}, Landroid/util/Log;->w(Ljava/lang/String;Ljava/lang/String;)I
   ```

3. 重编译 dex → 替换进 APK → 重签名（用 MIUI 平台签名**不可能**，见 §3 的签名问题）

> **注意**：这里会撞上"debug 签名不被系统接受"的墙。解决办法只有 CorePatch（LSPosed 模块）
> 或修改 framework 跳过签名校验——两者都有额外风险。见 §4。

#### A-3 提供兼容的 om_settings 数据（成功率最低，但不动代码）

如果 A-1 定位到它读的是**某个具体 XML 文件路径**（而不是 framework API 返回值），
可以在 Magisk 模块里放一份 A15 格式的该文件，让旧版读到期望的格式。

**排查方法**：A-1 第 4 步找到调用点后，看它读的是
- `Settings.*` 里的 key（→ 用 `settings put` 预置）
- `/data/system/*.xml`（→ 模块里 bind mount 一份）
- 某个 `ContentProvider`（→ 需要该 provider 存在）

**如果它读的是 framework 内部返回值，这条路不通。**

---

## 2. 崩溃点 B：资源 ID 语义错位

### 已确认的冲突

```
0x7f08039f
  旧版 12.3.5  → drawable/applock_guide_pre_button_selector
  新版 13.6.5  → drawable/app_predict_widget_folder_select
```

**同一个资源 ID，两个完全不同的资源。** 这是 ROM 版本迭代时资源表整体重排的结果，
不是个别条目——**全表几万个资源 ID 都可能错位**。

之前失败的日志：
```
E system_server: No package ID 7f found for resource ID 0x7f08039f / 0x7f1407e9
```

**这条错误的真实含义**：system_server 在 AssetManager 里查 `0x7f08039f` 时，
`package 7f`（即 securitycenter）**没有注册成功**——也就是说 APK 压根没被 PMS 接受，
不是"资源 ID 对不上"。

> **重要**：这条错误是**次生**的。只要 securitycenter 能正常加载，package 7f 就注册了，
> 这个错误自然消失。真正要修的是"为什么 PMS 没接受它"——即崩溃点 A。

### 修复方案

**B-1（推荐）：先不修，等 A 修好后再看**

如果 A 修好后 APK 能加载，`No package ID 7f` 会自动消失。
只有当应用**能启动但界面错乱/图标错误**时，才需要做真正的资源 ID 重映射。

**B-2（如果确实需要重映射）：固定资源 ID 重建**

```powershell
# 1) 反编译旧版（保留资源）
java -jar apktool.jar d -f -o sec_full system/product/priv-app/MIUISecurityCenter/MIUISecurityCenter.apk

# 2) 用新版 APK 导出 public.xml 作为 ID 基准
aapt2 dump resources <新版 securitycenter.apk> > new_res.txt
# 从 new_res.txt 提取 "resource 0x7f08039f drawable/app_predict_widget_folder_select" 这类映射

# 3) 在新版缺失的资源上，从新版 APK 复制原始文件到旧版 res/ 下
#    例如把 app_predict_widget_folder_select 的 png 拷进 sec_full/res/drawable*/

# 4) 用 --stable-ids 固定全部资源 ID 后重编译
aapt2 link --stable-ids stable_ids.txt -o out.apk ...
```

`stable_ids.txt` 的格式：
```
com.miui.securitycenter:drawable/app_predict_widget_folder_select = 0x7f08039f
com.miui.securitycenter:drawable/applock_guide_pre_button_selector = 0x7f0803a0
...
```

**工作量**：全表 3–4 万个资源需要对齐，且要找出所有被**外部包**（system_server / Launcher / Settings）引用的 ID。脚本可以自动生成大部分，但跨包引用需要单独扫描。

---

## 3. 签名问题（绕不过去的前置）

**三个 APK 用的是 MIUI 平台签名，我们没有私钥。**

- 只要**修改 APK 内容**（改 dex、改资源）→ 签名失效
- 重签只能用 debug key → `sharedUserId=android.uid.system` 校验失败 → PMS 拒绝
- `pm install -r -d` 对系统应用报 `INSTALL_FAILED_VERSION_DOWNGRADE`

**唯一出路**：CorePatch（LSPosed 模块，禁用签名校验）。

**但**：CorePatch 是 LSPosed 模块，而本设备的 LSPosed 2.2.1 存在模块不加载的问题
（`docs/DEVELOPMENT.md` 16.5）。Vector 2.2 同样。

**所以**：
- **A-2（改 smali）这条路会卡在签名上**
- **A-3（只加配置文件、不改 APK）这条路不需要重新签名** ← **优先选这条**

**结论**：如果 A-1 定位到"读某个文件/Settings key"，走 A-3，不用碰签名；
如果是 framework 返回值，这条路基本堵死。

---

## 4. 推荐执行顺序

```
第 1 步（必做，1h）
  A-1：反编译旧版 classes2.dex，定位 Application 里读 om_settings 的调用点
  ↓
第 2 步（决策点）
  读的是文件/Settings key？
    是 → A-3：不改 APK，用 Magisk 模块预置该文件     ← 唯一不碰签名可行路径
    否 → 停止，此路不通（framework API 差异不可修）
  ↓
第 3 步（若第 2 步走通）
  启用 oldgameturbo 模块 → 重启 → 观察 logcat
  ↓
第 4 步（若日志出现新的崩溃）
  逐个处理，每次只改一个变量
```

---

## 5. 验证与回滚

### 验证（每次重启后）

```bash
# 1. 是否循环崩溃
adb logcat -d | grep -E "FATAL EXCEPTION" -A5 | head -30

# 2. Application 是否起来
adb logcat -d | grep -E "Unable to instantiate application|Failed to parse XML"

# 3. package 7f 是否注册
adb logcat -d | grep "No package ID 7f"

# 4. 版本是否切换
adb shell dumpsys package com.miui.securitycenter | grep versionName
```

### 回滚

```bash
# 模块级（立即生效，需重启）
adb shell su -c 'touch /data/adb/modules/oldgameturbo/disable'
adb reboot

# 如果 boot loop 无法 adb：进 TWRP
#   → Mount /data
#   → 文件管理器创建 /data/adb/modules/oldgameturbo/disable
#   → 重启

# 清理脏更新（如果曾 pm install 过）
adb shell su -c 'pm uninstall-system-updates com.miui.securitycenter'
adb reboot
```

**回滚后必查**：
```bash
adb shell pm path com.miui.securitycenter
# 必须是 /product/priv-app/MIUISecurityCenter/MIUISecurityCenter.apk
```

---

## 6. 成功率评估

| 路径 | 成功率 | 依据 |
|---|---|---|
| A-3（不改 APK，预置配置） | **20–30%** | 取决于第 1 步定位结果；若读的是 framework 返回值则为 0 |
| A-2（改 smali + CorePatch） | **< 10%** | 卡在 CorePatch 不工作（LSPosed 模块加载缺陷） |
| B-2（资源 ID 全表重映射） | **< 5%** | 3–4 万资源对齐 + 跨包引用扫描，且仍需签名绕过 |
| 什么都不做，维持 v1.02 | — | 已可用的唯一方案 |

**核心判断**：`om_settings` 来自 `miui-framework.jar`，说明旧版调用了**框架 API**。
如果它在 Application 初始化里是**硬依赖**（读不到就抛异常），那么不改 framework 就修不好——
而改 framework 的风险远大于收益。

**建议**：先做第 1 步（反编译定位），拿到调用点再决定要不要继续。这一步不碰设备，零风险。

---

## 7. 附：本次取证用到的命令

```bash
# 资源 ID 语义对比
aapt2 dump resources <旧APK> | grep -E "0x7f08039f|0x7f110032|0x7f110033"
aapt2 dump resources <新APK> | grep -A2 "0x7f08039f"

# manifest application 属性
aapt2 dump xmltree <旧APK> --file AndroidManifest.xml | sed -n '/E: application/,/E: /p'

# network security config 内容
aapt2 dump xmltree <旧APK> --file res/8GD.xml

# om_settings 全盘搜索
find /system /product /system_ext /vendor /data/system -maxdepth 3 -iname "*om_setting*"
for f in /system_ext/framework/miui-framework.jar; do unzip -p $f classes.dex | grep -ac om_settings; done

# 签名比对
apksigner verify --print-certs <APK> | grep "SHA-256 digest"
```
