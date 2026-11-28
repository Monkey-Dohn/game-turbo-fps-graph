# Game Turbo 帧率曲线改造（HyperOS 4 / Android 17）

给小米澎湃 OS 4 的 Game Turbo 性能面板恢复帧率曲线，并尝试把面板外观还原成旧版（v12.3.5）的 `251×54dp` 样式。

> **当前状态：分支工作未合入主线，`v1.02` 是唯一实测可用的发布版本。**
> 旧版面板还原在这台设备上被 Xposed 框架限制卡住，详见 [已知问题](#已知问题)。

---

## 适用环境

| 项目 | 值 |
|---|---|
| 机型 | Xiaomi `M2007J17C` / `gauguinpro` |
| 系统 | HyperOS `4.0.5.0.XPCCNXM` |
| Android | 17 / SDK 37 |
| Build | `CP2A.260605.016` |
| Game Turbo 宿主 | `com.miui.securitycenter` `13.6.5-261003.0.1` |
| Root | Magisk 31.1 + Zygisk Next |
| Hook 框架 | LSPosed 2.2.1 / Vector 2.2（两者在本机均有兼容性问题） |
| 模块包名 | `com.xiaomi.fpsgraph` |

其它机型或 HyperOS 版本可以复用思路，但布局资源 ID 和混淆后的类名可能不同，**不保证直接可用**。不要为了适配其它版本去替换系统 APK。

---

## 版本状态

| 版本 | 状态 | 说明 |
|---|---|---|
| `v1.02` | ✅ **可用** | 曲线恢复 + 36dp 圆环 + 均衡蓝/性能红；面板开着 0 jank，关闭后 CPU 0.0% |
| `v1.03`–`v1.05` | 实验 | 历史版本，均未解决「关面板再开曲线接不上」 |
| `v1.06` | ⚠️ **未生效** | 增加了 `Entry.smali`（libxposed 现代 API）与 `PanelHook` 的 54dp/251dp 参数，但模块在本机无法被框架加载 |

---

## 核心结论（静态分析已验证）

**新旧版本的 `FrameRateView` 是同一份实现**：

- `12.3.5` 与 `13.6.5` 的 `com.miui.gamebooster.framerate.FrameRateView.smali` **行数完全相同（1948 行）**，常量位置逐行对应
- 三个绘制参数默认值一致：
  - `gb_frame_rate_view_default_inner_padding` = **6.0dip**
  - `gb_frame_rate_view_curve_width` = 2.0dip
  - `gb_frame_rate_view_scale_text_size` = 8.0dip

**所以曲线绘制逻辑从未改变，视觉差异 100% 来自布局**：

| | 旧版布局 | 新版布局 |
|---|---|---|
| `frame_rate_view` | `251dp × 54dp`，默认可见 | `0dp × 0dp`，`visibility=gone` |
| 约束 | 居中（constraintStart/End） | 仅 Start/Top |

旧布局资源在新版 APK 中**仍然存在**（`layout/game_toolbox_performance_panel_view` = `0x7f0e01df`，`id/game_mode_fps_graphic` = `0x7f0b0516`），只是没有代码引用。

---

## 项目结构

| 路径 | 用途 |
|---|---|
| `src/Main.smali` | 老 API 入口（`IXposedHookLoadPackage`），注册全部 Hook |
| `src/Entry.smali` | 现代 libxposed API 入口（`XposedModule` + `XposedModuleInterface` 的 6 个方法） |
| `src/PanelHook.smali` | 恢复曲线、自绘圆形表盘、调整 FPS 位置；v1.06 增加 `54dp` / `251dp` / `setPadding(6dp)` |
| `src/PanelSwapHook.smali` | 实验：inflate 后把 `PerformancePanelViewNew` 替换为旧面板 |
| `src/GraphScaleHook.smali` | 曲线横向铺满（`getCoordinatorSizeX`） |
| `unsigned.apk` | 基础壳（manifest + `resources.arsc` + `assets/xposed_init`） |
| `build-module.ps1` | **完整构建链路**：smali→dex、重打 zip（`resources.arsc` 保持 STORED）、`zipalign -f 4`、`apksigner` |
| `rebuild.ps1` | 简化版：只替换 dex |
| `debug.keystore` | 调试签名，非生产 key |
| `docs/DEVELOPMENT.md` | 完整开发复盘（991 行，含 16.9 节真实根因） |
| `docs/NEXT-STEPS.md` | 可执行步骤手册（已完成标记 + 5 条根因摘要） |
| `docs/PUBLISH-TO-GITHUB.md` | 发布手册（SSH deploy key / hosts / API 通道） |

---

## 构建

```powershell
# 完整链路（推荐）
.\build-module.ps1 -Template ".\unsigned.apk" -Out ".\fpsgraph.apk"

# 或简化版
.\rebuild.ps1
```

**关键要求**：`resources.arsc` 必须以 **STORED（不压缩）** 存储且 **4 字节对齐**，否则 Android R+ 报：

```
Failure [-124: Failed parse during installPackageLI: Targeting R+ (version 30 and above)
requires the resources.arsc of installed APKs to be stored uncompressed and aligned on a 4-byte boundary]
```

`zipalign` 对某些包结构会报 `Unable to open ... as zip archive`，此时用 Python 手工构建 zip（见 `docs/DEVELOPMENT.md` 16.8）。

---

## 已知问题

### 1. 模块在框架中不加载（阻塞 v1.06）

LSPosed 2.2.1 与 Vector 2.2 都出现同一现象：

```
:ui 进程里：
  vector so  = 4 处   ← 注入器进去了
  zygisk so  = 6 处   ← 底层机制在
  libxposed  = 0      ← 框架本体缺席 → 模块永远收不到回调
```

- `securitycenter:ui` 跑在 **uid 1000（system）**，不是 app 的 10300
- scope 已试：`android/0`、`com.miui.securitycenter/0`、`system/0`（含 `cli scope set` 覆盖写）
- 参考 Vector issue [#1104](https://github.com/JingMatrix/Vector/issues/1104)：framework scope 有两种拼写（`system` / `android`），只有 `system` 会被 `systemServerModuleRows()` 读到——但那条针对 `system_server`，`:ui` 不是它

**结论**：Vector 对 `uid 1000` 进程不加载 libxposed 运行时，非配置可解。

### 2. 关面板再开曲线接不上

新版面板 `detach` 时调用 `FrameRateViewController.g()` → `unbindService` + `stopService`，而 `FrameRateDataService` 是 bind-only 且数据只存在内存 `CopyOnWriteArrayList` 里。拦截 `release` 会导致 `ServiceConnection` 泄漏 + 回调 fan-out → 严重卡顿。

### 3. 改 APK 布局路线不可行

debug 签名的系统 APK 会被 PMS 拒绝，`com.miui.securitycenter` 会**整个从系统消失**。恢复方法：`pm uninstall-system-updates com.miui.securitycenter`。

需要 CorePatch 关闭签名校验，而 CorePatch 是 LSPosed 模块——回到问题 1。

---

## 环境踩坑速查

| 坑 | 现象 | 解法 |
|---|---|---|
| `service.sh` 权限 644 | `lspd`/`vectord` 不启动，日志只有一行 | `chmod 755 service.sh daemon lspd` |
| Magisk 31.1 | 对含 `zygisk/` 目录的模块打 `ignore`，`service.sh` 不执行 | `/data/adb/service.d/` 加等 `boot_completed` 的保险脚本 |
| `pm install -r` 系统应用 | 装成 `/data/app` 更新层，Activity 全解析失败 | `pm uninstall-system-updates` |
| `apktool b -s` | `-s` 只对 `decode` 有效 | 删 `smali*/` 目录，让它用 `original/` 的 dex |
| apktool 重建丢 dex | 只剩 `classes2.dex` | 从原 APK 补 `classes/3/4.dex` |
| 锁屏下 `am start` | 报 `Activity does not exist` | `adb shell wm dismiss-keyguard` |
| `MainActivity` 打不开 | 误判为损坏 | 正常现象，安全中心入口是设置→安全 |

---

## License

[MIT](LICENSE)

本项目与小米 / 小米澎湃 OS 官方无关；Xiaomi、HyperOS、Game Turbo 是其各自权利人的商标。使用本改造造成的设备问题由使用者自行承担。
