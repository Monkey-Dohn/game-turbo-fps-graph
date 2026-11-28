# 交接：把本轮改动发到 GitHub

> 本文写给接手的 agent。目标：把本地仓库 `C:\Users\Dohn\Desktop\FPS帧率图改造`
> 当前工作区的改动提交并推送到 <https://github.com/Monkey-Dohn/game-turbo-fps-graph>，
> 并发布一个 `v1.06` release。

---

## 0. 当前仓库状态（2026-11-28 22:30）

```
分支: main  上游: origin/main @ 43bf397 (chore: set module versionName to 1.02)
现有 tag: v17, v1.02
```

**未提交改动**：

| 状态 | 文件 | 说明 |
|---|---|---|
| `M` | `docs/DEVELOPMENT.md` | 新增 16.5–16.9 节（LSPosed/Vector 排查全过程、真实根因） |
| `M` | `README.md` | 已重写：当前状态、版本表、已知问题、踩坑速查 |
| `M` | `rebuild.ps1` | 工具链路径改为 C 盘（F 盘已离线），补 `antlr3.jar` |
| `M` | `src/Main.smali` | 注册 `PanelSwapHook` |
| `M` | `src/PanelHook.smali` | 54dp / 251dp / `setPadding(6dp)` |
| `??` | `docs/NEXT-STEPS.md` | 新：可执行步骤手册 |
| `??` | `build-module.ps1` | 新：完整构建链路 |
| `??` | `src/Entry.smali` | 新：libxposed 现代 API 入口（6 个接口方法） |
| `??` | `src/PanelSwapHook.smali` | 新：inflate 后替换面板实例 |

**已清理**（不入库）：`zipalign.exe`、`unsigned.apk.bak93`、`classes.dex`、`*.idsig`、各中间 APK。
`.gitignore` 已排除 `fpsgraph*.apk`、`*.idsig`、`classes.dex` 等。

---

## 1. 提交前必读：这次发布的是什么

**本轮改动没有让功能变好，反而引入了回归**——务必如实写进 release notes：

- `v1.02` 是唯一实测可用的版本（曲线 + 圆环 + 配色）
- `v1.06` 增加了旧版面板还原的代码路径，但在本机 **无法被 Xposed 框架加载**
- 失败原因是框架层限制（Vector 对 `uid 1000` 进程不加载 libxposed 运行时），不是代码错误
- 根因、排查过程、9 条环境坑全部记录在 `docs/DEVELOPMENT.md` 第 16 章

**建议的 release 定位**：`v1.06` 标为 **pre-release**，正文注明"实验性，模块在本机不加载，功能未验证"。

---

## 2. 提交步骤

```powershell
cd "C:\Users\Dohn\Desktop\FPS帧率图改造"

git add -A

git commit -m "feat(v1.06): add libxposed entry, panel swap hook, old-panel layout params

- src/Entry.smali: modern libxposed entry (XposedModuleInterface, 6 methods)
- src/PanelSwapHook.smali: replace PerformancePanelViewNew after inflate
- src/PanelHook.smali: FrameRateView 54dp/251dp + setPadding(6dp)
- src/Main.smali: register PanelSwapHook
- build-module.ps1: full build chain (smali->dex, STORED arsc, zipalign, sign)
- docs/DEVELOPMENT.md: 16.5-16.9 LSPosed/Vector investigation and real root cause
- docs/NEXT-STEPS.md: executable step-by-step handoff
- README.md: rewrite with current status and known issues

Note: module does not load under Vector 2.2 on this device (uid 1000
processing); v1.02 remains the only working release."
```

---

## 3. 推送

**网络通道**（重要，沿用已有配置）：

| 端点 | 状态 | 用途 |
|---|---|---|
| `api.github.com` | 200 稳定 | 查仓库、建 release、上传 asset |
| `github.com` | hosts 指向 `20.6.7.17` | 网页/SSH 可通；OAuth token 端点被掐 |
| `ssh.github.com:443` | 可用 | **推送走这条** |

SSH 配置已就绪：

```
~/.ssh/config:
  Host github.com
    HostName ssh.github.com
    Port 443
    IdentityFile ~/.ssh/id_ed25519_github
```

deploy key 已作为仓库 `game-turbo-fps-graph` 的 **deploy key（read_only=false）** 登记。

```powershell
git push origin main
```

---

## 4. 打 tag 与发布 release

```powershell
git tag -a v1.06 -m "v1.06: experimental old-panel restoration (not loaded by framework)"
git push origin v1.06
```

**Release 正文建议**（可直接用）：

```markdown
## ⚠️ 实验性版本，功能未验证

本版本的旧版面板还原代码**在这台设备上无法被 Xposed 框架加载**，
`v1.02` 仍是唯一实测可用的版本。

### 新增
- `src/Entry.smali` — libxposed 现代 API 入口（`XposedModuleInterface` 6 个方法）
- `src/PanelSwapHook.smali` — inflate 后把 `PerformancePanelViewNew` 换为旧面板
- `src/PanelHook.smali` — `FrameRateView` 尺寸改为旧版 `251×54dp` + `setPadding(6dp)`
- `build-module.ps1` — 完整构建链路（`resources.arsc` 保持 STORED + 4 字节对齐）
- `docs/DEVELOPMENT.md` 16.5–16.9 — 框架排查全过程与真实根因
- `docs/NEXT-STEPS.md` — 可执行步骤手册

### 已知问题
1. **模块不加载**：LSPosed 2.2.1 / Vector 2.2 都注入成功，但 `securitycenter:ui`
   （uid 1000）里 `libxposed` 运行时为 0，模块收不到回调。scope 三种拼写都试过。
2. **关面板再开曲线不接**：新版面板 detach 即 `stopService`，数据只在内存
3. **改 APK 布局不可行**：debug 签名被 PMS 拒绝，需要 CorePatch（也是 LSPosed 模块）

### 静态结论
新旧版本的 `FrameRateView.smali` **行数完全相同（1948 行）**，绘制参数默认值一致
（6dp 内边距 / 2dp 线宽 / 8dp 刻度）。视觉差异只来自布局尺寸。

### 环境
Xiaomi `M2007J17C` / HyperOS `4.0.5.0.XPCCNXM` / Android 17 / SDK 37
```

---

## 5. 上传 APK 附件（可选）

`v1.02` 的 APK 在 `fpsgraph_v1.02.apk`（被 `.gitignore` 排除，需手动上传）：

```powershell
$tag = "v1.06"
$apk = "C:\Users\Dohn\Desktop\FPS帧率图改造\fpsgraph_v1.06.apk"
$token = $env:GH_TOKEN   # 需要 repo 权限

# 1) 创建 release
$rel = curl.exe -sS -X POST `
  -H "Authorization: token $token" `
  -H "Accept: application/vnd.github+json" `
  -d "{\"tag_name\":\"$tag\",\"name\":\"v1.06 (experimental)\",\"prerelease\":true,\"body\":\"see commit\"}" `
  https://api.github.com/repos/Monkey-Dohn/game-turbo-fps-graph/releases

# 2) 取 upload_url，再 POST --data-binary 上传
```

> `v1.02` 的 release 已存在，如果只是更新文档不需要动它。

---

## 6. 注意事项

1. **不要**把 `fpsgraph*.apk`、`classes.dex`、`*.idsig` 提交进 git（`.gitignore` 已排除）
2. **不要**为了发版而修改 `v1.02` 的 tag 或 release
3. 提交信息不要声称"修复"或"完成"——本轮没有解决任何用户可见问题
4. 推送前先 `git status` 确认没有把 `zipalign.exe`、`unsigned.apk.bak93` 带进去
5. 如果 `git push` 报 SSH 失败，检查 `~/.ssh/config` 是否指向 `ssh.github.com:443`

---

## 7. 相关文档

| 文件 | 内容 |
|---|---|
| `docs/DEVELOPMENT.md` | 991 行完整复盘（16.9 节是真实根因） |
| `docs/NEXT-STEPS.md` | 可执行步骤 + 5 条根因摘要 |
| `docs/PUBLISH-TO-GITHUB.md` | 最初的发布手册（SSH deploy key / hosts 细节） |
| `README.md` | 已重写，含版本状态表与已知问题 |
