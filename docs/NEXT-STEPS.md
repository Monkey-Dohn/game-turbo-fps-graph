# 下一步操作步骤（交接给下一个 agent）

> **状态：✅ 已于 2026-11-28 19:20 全部执行完成（A–D 四步均通过）。**
>
> **本文保留为"复核流程"，但第 1 节的"模块 APK 结构畸形"判断已被推翻。**
> 真实根因见 `docs/DEVELOPMENT.md` **16.9 节**，摘要：
>
> 1. **Zygisk 根本没在工作**——`zygisksu` 目录有 `disable` 标记、Magisk `zygisk=0`，
>    zygote maps 里零个 zygisk 库；移除标记后恢复
> 2. Magisk 31.1 对含 `zygisk/` 的模块打 `ignore`，`service.sh` 不执行 →
>    用 `/data/adb/service.d/zz_vector_boot.sh` 等 `boot_completed` 后拉起 `vectord`
> 3. **`securitycenter:ui` 跑在 uid 1000（system）**，作用域必须加 `android/0`，
>    只写 `com.miui.securitycenter/0` 进不去 `:ui`
> 4. `Entry.smali` 必须实现 `XposedModuleInterface` 的 **6 个**抽象方法，
>    只写 `onPackageLoaded` 不会被回调
> 5. **每次重装模块 APK 必须重启**，让框架重新扫描 `/data/app/~~xxx==` 路径
>
> 步骤 D 实测：`curve h=148`px ≈ **54dp**，宽度 251dp，曲线铺满、FPS 59。
>
> 下面保留原始步骤文本，供日后复核或换设备时参考。

---


> 目标：把 Game Turbo 面板里的帧率曲线恢复成旧版外观（`251×54dp` + `innerPadding 6dp` + 默认可见）。
> 前置结论见 `docs/DEVELOPMENT.md` 第 16 章。本文只写**可执行步骤**。

---

## 0. 当前基线（2026-11-28 16:00）

设备：`M2007J17C` / gauguinpro / HyperOS 4.0.5.0 / Android 17 / SDK 37

| 项 | 状态 |
|---|---|
| `MIUISecurityCenter` | 原版 `13.6.5-261003.0.1`，`/product/priv-app/MIUISecurityCenter/MIUISecurityCenter.apk` |
| bind mount | 0 个 |
| `zygisk_lsposed` | `disable`（文件在，8 MB） |
| `zygisk_vector` | `disable`（文件在，9 MB） |
| `oldgameturbo` | `disable` |
| `com.xiaomi.fpsgraph` | 已装（`xposedminversion=93`），Vector 侧 `disabled` |
| 游戏加速开关 | `pref_open_game_booster=1` |
| 必要备份 | `F:\device_backup\boot_20261127.img`、`vbmeta_20261127.img` |

**可用产物**：

```
C:\Users\Dohn\AppData\Local\Temp\patched_sec_signed.apk    65 MB（布局已改 251×54dp，debug 签名）
C:\Users\Dohn\Desktop\FPS帧率图改造\fpsgraph.apk            17 KB（含 PanelSwapHook）
C:\Users\Dohn\Desktop\FPS帧率图改造\src\*.smali             源码
C:\Users\Dohn\AppData\Local\Temp\buildtools_smali\          smali 工具链（需重建）
C:\Users\Dohn\Desktop\DSH\tools\bt34\android-14\            aapt2 / apksigner / zipalign
```

> F 盘已离线，`rebuild.ps1` 里的 `$SmaliRoot` / `$BuildTools` 需指向上面两个 C 盘路径。

---

## 1. 为什么要重做模块 APK

当前 `fpsgraph.apk` 的 `resources.arsc` 只有 **40 字节**（正常应为数百 KB），是我手工重建时留下的畸形结构。
LSPosed 2.2.1 与 Vector 2.2 **都能列出该模块、都能启用、scope 也正确，但运行时都不加载**
（`handleLoadPackage` 从不执行，`/proc/<:ui pid>/maps` 里 `grep fpsgraph` = 0）。

**首要任务：用 aapt2 从零生成标准 APK 壳**，排除结构问题。

---

## 2. 步骤 A —— 重建标准模块 APK（10–15 分钟）

### A1 准备最小资源与清单

```bash
mkdir -p /c/Users/Dohn/AppData/Local/Temp/modbuild/res/values
mkdir -p /c/Users/Dohn/AppData/Local/Temp/modbuild/assets
```

`res/values/strings.xml`：
```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="app_name">FPS Graph</string>
</resources>
```

`AndroidManifest.xml`（放在 `modbuild/` 根）：
```xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.xiaomi.fpsgraph"
    android:versionCode="4"
    android:versionName="1.03">
    <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="36" />
    <application android:label="@string/app_name" android:hasCode="true">
        <meta-data android:name="xposedmodule" android:value="true" />
        <meta-data android:name="xposeddescription" android:value="Restore Game Turbo FPS graph" />
        <meta-data android:name="xposedminversion" android:value="93" />
        <meta-data android:name="xposedscope" android:resource="@array/xposedscope" />
    </application>
</manifest>
```

`res/values/arrays.xml`（scope 声明，可省）：
```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string-array name="xposedscope">
        <item>com.miui.securitycenter</item>
    </string-array>
</resources>
```

`assets/xposed_init`（**结尾必须有换行**）：
```
com.xiaomi.fpsgraph.Main
```

### A2 用 aapt2 编译并链接

```bash
BT=/c/Users/Dohn/Desktop/DSH/tools/bt34/android-14
MB=/c/Users/Dohn/AppData/Local/Temp/modbuild

"$BT/aapt2.exe" compile --dir "$MB/res" -o "$MB/res.zip"
"$BT/aapt2.exe" link \
  -o "$MB/base.apk" \
  -I /c/Users/Dohn/Desktop/DSH/tools/bt34/android-14/android.jar \
  --manifest "$MB/AndroidManifest.xml" \
  -R "$MB/res.zip" \
  --auto-add-overlay
```

> `android.jar` 若不在 bt34 目录，从 Android SDK `platforms/android-36/android.jar` 取。

### A3 塞入 dex 与 xposed_init

```bash
cd /c/Users/Dohn/Desktop/FPS帧率图改造
SMROOT=/c/Users/Dohn/AppData/Local/Temp/buildtools_smali   # 若不存在，从 DSH/tools 找 smali.jar 系列

java -cp "$SMROOT/smali.jar;$SMROOT/dexlib2.jar;$SMROOT/guava.jar;$SMROOT/antlr.jar;$SMROOT/antlr3.jar;$SMROOT/jcommander.jar;$SMROOT/util.jar" \
  org.jf.smali.Main assemble -a 28 -o classes.dex src

python - <<'EOF'
import zipfile, os
MB = r'C:/Users/Dohn/AppData/Local/Temp/modbuild'
zin = zipfile.ZipFile(os.path.join(MB,'base.apk'))
zout = zipfile.ZipFile(os.path.join(MB,'module_raw.apk'), 'w', zipfile.ZIP_DEFLATED)
for item in zin.infolist():
    zout.writestr(item, zin.read(item.filename))
zout.writestr('classes.dex', open('classes.dex','rb').read())
zout.writestr('assets/xposed_init', b'com.xiaomi.fpsgraph.Main\n')
zin.close(); zout.close()
print('size', os.path.getsize(os.path.join(MB,'module_raw.apk')))
EOF
```

### A4 签名并校验

```bash
BT=/c/Users/Dohn/Desktop/DSH/tools/bt34/android-14
cd /c/Users/Dohn/Desktop/FPS帧率图改造
cp /c/Users/Dohn/AppData/Local/Temp/modbuild/module_raw.apk fpsgraph_v103.apk
"$BT/apksigner.bat" sign --ks debug.keystore --ks-pass pass:android \
  --key-pass pass:android --ks-key-alias androiddebugkey \
  --out fpsgraph.apk fpsgraph_v103.apk

"$BT/aapt2.exe" dump badging fpsgraph.apk | head -2
"$BT/aapt2.exe" dump resources fpsgraph.apk | head -8   # 确认 arsc 不再是 40 字节
```

**验收标准**：`resources.arsc` > 10 KB，`aapt2 dump badging` 能输出包名，`classes.dex` 含 `Lcom/xiaomi/fpsgraph/Main;`。

---

## 3. 步骤 B —— 启用 Vector 并绑定模块（5 分钟）

```bash
ADB=/c/platform-tools/adb.exe
D=192.168.0.110:5555      # 若无线断开，先 adb connect
$ADB -s $D install -r fpsgraph.apk

# 启用 Vector
$ADB -s $D shell "su -c 'rm -f /data/adb/modules/zygisk_vector/disable'"

# 确认 Vector 存在（若目录被删，重新装官方 zip）
$ADB -s $D shell "su -c 'ls /data/adb/modules/zygisk_vector/module.prop'"

# 绑定模块
C=/data/adb/modules/zygisk_vector/cli
$ADB -s $D shell "su -c '$C modules enable com.xiaomi.fpsgraph'"
$ADB -s $D shell "su -c '$C scope set com.xiaomi.fpsgraph com.miui.securitycenter/0'"
$ADB -s $D shell "su -c '$C modules ls | grep -i fpsgraph'"
$ADB -s $D shell "su -c '$C scope ls com.xiaomi.fpsgraph'"

$ADB -s $D reboot
```

> Vector 官方 zip：`https://api.github.com/repos/JingMatrix/Vector/releases/latest` →
> 取 `Vector-v2.2-3080-Release.zip`（9 MB）。
> GitHub 网页不通时用 `Accept: application/octet-stream` 走 API 的 asset 下载。
> **安装后必须 `chmod 755 service.sh daemon`**，否则 `vectord` 不启动。

---

## 4. 步骤 C —— 验证模块是否加载（3 分钟）

```bash
ADB=/c/platform-tools/adb.exe; D=192.168.0.110:5555
$ADB -s $D shell "settings put system pref_open_game_booster 1"
$ADB -s $D shell "am start -n com.tencent.tmgp.dfm/com.epicgames.ue4.GameActivity"
sleep 30
$ADB -s $D shell "input swipe 60 60 800 800 400"   # 滑出 Game Turbo
sleep 10

# 判定 1：模块日志
$ADB -s $D shell "logcat -d | grep -i 'FPSGraph' | grep -v adbd"

# 判定 2：APK 是否被映射进 :ui
UI=$($ADB -s $D shell "pidof com.miui.securitycenter:ui" | tr -d '\r')
$ADB -s $D shell "su -c 'grep -c -i fpsgraph /proc/$UI/maps'"
```

**通过标准**：
- `FPSGraph: loaded in com.miui.securitycenter` 出现
- `grep fpsgraph /proc/$UI/maps` ≥ 1

**未通过则**：
1. 确认锁屏已解除（`isKeyguardShowing=false`），锁屏下 `am start` 一律报错
2. `cli status` 应显示 `Enabled Modules: 1`
3. 若仍为 0 → 模块 APK 结构仍有问题，回到步骤 A 检查 `resources.arsc` 大小

---

## 5. 步骤 D —— 把曲线改成旧版尺寸（5 分钟）

模块加载成功后才能做。改 `src/PanelHook.smali`：

```smali
# 高度：60dp → 54dp
const/high16 v0, 0x42700000    # 60.0f  →  改成  0x42580000（54.0f）

# 宽度：MATCH_PARENT → 251dp
const/4 v0, -0x1               # -1 = MATCH_PARENT  →  改成  0x437b0000（251.0f）转 int
```

> `251.0f` 的 `floatToIntBits` = `0x437b0000`，54.0f = `0x42580000`。
> 若 `PanelHook` 用 `LayoutParams.FILL_PARENT`，改成 `(int) 251f` 需要用 `invoke-static {v1}, Ljava/lang/Float;->floatToIntBits(F)I` 或直接写常量。

重编 → 安装 → 重启 game 进程 → 截图对比旧版布局。

**参考旧版布局**（`res/layout/game_toolbox_performance_panel_view.xml`，4585 B）：
```xml
<com.miui.gamebooster.framerate.FrameRateView
    android:id="@7F0B0516"
    android:layout_width="@7F0708E1"     <!-- 251dp -->
    android:layout_height="@7F070A50"    <!-- 54dp -->
    app:innerPadding="6.0dip"
    app:layout_constraintEnd_toEndOf="parent"
    app:layout_constraintStart_toStartOf="parent"
    app:layout_constraintTop_toBottomOf="@7F0B04E7" />
```

---

## 6. 备选路线：改 APK 布局（不推荐，卡在签名）

如果步骤 A–D 失败，可走 `docs/DEVELOPMENT.md` 16.4 的改 APK 路线，但要注意：

1. **必须同时启用 CorePatch**（Vector 侧同样可装），否则 debug 签名 APK 会被 PMS 拒绝，
   `com.miui.securitycenter` 会**整个从系统消失**
2. 恢复方法：`pm uninstall-system-updates com.miui.securitycenter` → 重启
3. 该路线在 2026-11-28 已验证会失败（CorePatch 未生效时）

---

## 7. 回滚（任何一步出问题）

```bash
ADB=/c/platform-tools/adb.exe; D=192.168.0.110:5555

# 停框架
$ADB -s $D shell "su -c 'touch /data/adb/modules/zygisk_vector/disable'"
$ADB -s $D shell "su -c 'touch /data/adb/modules/zygisk_lsposed/disable'"

# 停挂载
$ADB -s $D shell "su -c 'touch /data/adb/modules/oldgameturbo/disable'"

# 清脏更新（若曾 pm install 过 securitycenter）
$ADB -s $D shell "su -c 'pm uninstall-system-updates com.miui.securitycenter'"

$ADB -s $D reboot
```

**验收**：`pm path com.miui.securitycenter` 必须指向 `/product/priv-app/MIUISecurityCenter/MIUISecurityCenter.apk`。

---

## 8. 关键坑位速查

| 坑 | 现象 | 解法 |
|---|---|---|
| `service.sh` 权限 644 | `lspd`/`vectord` 不启动，日志只有一行 | `chmod 755 service.sh daemon lspd` |
| `pm install -r` 系统应用 | 装成 `/data/app` 更新层，Activity 全失效 | `pm uninstall-system-updates` |
| 锁屏下 `am start` | `Activity class does not exist` | 先解锁，`isKeyguardShowing=false` |
| `apktool b -s` | `-s` 只对 `decode` 有效，`build` 仍编 smali | 删 `smali*` 目录，让它用 `original/` |
| apktool 重建丢 dex | 只剩 `classes2.dex` | 从原 APK 补 `classes/3/4.dex` |
| `values-ug-rCN/strings.xml` | XML 非良构（line 6978） | 删该语言目录 |
| `dimens.xml` 私有资源 | `@android:dimen/... is private` | 改成固定值 |
| PowerShell Zip Update | `size/crc32 mismatch` | 改用 Python `zipfile` 重建 |
| `MainActivity` 打不开 | 误判为损坏 | 它是正常现象，入口是设置→安全 |
