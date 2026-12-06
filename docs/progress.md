# 进展记录

按时间顺序追加。只记录已经发生的事实和明确的状态。

## 2026-12-06

### 仓库与工程状态

- 已 fork `https://github.com/HarryHello/ba-click-mac` 到 `https://github.com/KafuuKion/ba-click-mac`。
- 已 clone 到项目文件夹，并将仓库内容平铺到项目根目录 `/Users/kion_ct/Documents/Dev/ba-click-mac`。
- 远端：
  - `origin` = `https://github.com/KafuuKion/ba-click-mac.git`
  - `upstream` = `https://github.com/HarryHello/ba-click-mac.git`
- 当前分支 `main`，与 `upstream/main` 同步，尚无代码改动。
- 本机环境：macOS 26.5.2（25F84），Apple M5，Xcode 26，Swift 6.3.3。

### 代码结构初查

- `Sources/BaClickMac/main.swift`：入口。启动前调用 `SingleInstance.acquire()`，拿不到锁直接 `exit(0)`。
- `Sources/BaClickMac/SingleInstance.swift`：用 `flock` 锁 `~/.ba-click-mac.lock` 实现单实例。
- `Sources/BaClickMac/AppDelegate.swift`：管理每屏一个透明 `NSPanel` 叠层、全局鼠标监听、渲染循环、菜单栏图标、设置面板。
- `Sources/BaClickMac/SettingsPanel.swift`：设置面板 `SettingsPanelController`，`show()` 负责定位和前置。
- `Sources/BaClickMac/MouseMonitor.swift`：全局鼠标事件监听，把点击和移动交给 AppDelegate。
- `Sources/BaClickMac/Renderer.swift`、`ParticleSystem.swift`、`DrawPacer.swift`：渲染、粒子、绘制节流。

### 第1项：重复启动呼出设置面板

- 现状：第二个进程在 `main.swift` 里检测到锁被占用后直接退出，不会通知已运行实例。
- 方案：第二个进程退出前发送跨进程通知；已运行实例收到后调用 `settingsPanel.show()`。
- 状态：已实现并验证。详见下方「第1项实现与验证」。

### 第2项：避免被系统截图窗口选择器识别

- 已完成调研，详见 `docs/research.md`。
- 关键结论：
  - `NSWindow.sharingType = .none` 只能阻止内容被捕获，不能阻止系统截图选择器命中叠层。
  - 真实案例中，`sharingType = .none` 且位于 shielding level 的全屏叠层仍被选择器选中，随后截图保存失败。
  - 本机实验确认：`.none` 窗口的 `kCGWindowSharingState = 0`，`SCShareableContent` 仍列出该窗口，`screencapture -l` 捕获该窗口会失败。
- 采用方案：系统截图 UI 进程 `com.apple.screencaptureui` 运行时临时隐藏叠层，退出后恢复；叠层同时设置 `sharingType = .none`，避免进入截图和录屏画面。
- 状态：已实现；隐藏/恢复机制已验证，系统窗口截图需要用户实际按键验证。详见下方「第2项实现与验证」。

### 第4项：采样率可行性

- 状态：待调研。本轮不实现。

### 过程事故记录

- 2026-12-06 约 18:59，为确认系统截图 UI 的进程，使用 `osascript` 模拟了 ⌘⇧4。系统截图界面被打开，随后该次 shell 调用被中断（harness 显示「Command interrupted by the user」）。
- 事后检查：无残留 `screencapture`／`screencaptureui`／测试进程，仓库文件无损坏。
- 后续约束：不再用模拟全局快捷键的方式测试；改用直接启动 `screencapture -i`、`open -a Screenshot` 或进程日志观察。

### 第1项实现与验证

实现文件：

- 新增 `Sources/BaClickMac/InstanceActivation.swift`：第二个进程退出前，通过 `DistributedNotificationCenter` 发送 `local.ba-click-mac.show-settings` 通知。
- `Sources/BaClickMac/main.swift`：拿不到 `flock` 时改为发送通知再退出。
- `Sources/BaClickMac/AppDelegate.swift`：
  - 监听上述通知，收到后调用 `showSettingsPanel()`。
  - 新增 `applicationShouldHandleReopen(_:hasVisibleWindows:)`，覆盖 Finder `open` 已运行应用的路径。
- `Sources/BaClickMac/SettingsPanel.swift`：`show()` 改成 `orderFrontRegardless()` + `makeKey()`，并在最小化时先 `deminiaturize`。

验证结果（2026-12-06）：

1. 直接运行命令行二进制两次：
   - 第一个进程继续运行。
   - 第二个进程退出码 0，日志：`[instance] another BA Click is already running — requesting settings panel`。
   - 第一个进程日志：`[instance] settings panel requested by a second launch`。
   - `CGWindowListCopyWindowInfo` 中看到标题为 `BA Click 設定`、layer 2、尺寸 360×790 的面板窗口。
2. 运行 `build/BaClickMac.app` 后再次执行 `open build/BaClickMac.app`：
   - 没有产生第二个进程。
   - 日志：`[instance] reopen requested — showing settings panel`。
   - 面板窗口可见。

### 第2项实现与验证

实现文件：

- 新增 `Sources/BaClickMac/ScreenshotMode.swift`：`ScreenshotUIMonitor` 每 0.2 秒检查 `com.apple.screencaptureui` 和 `com.apple.screenshot.launcher` 是否在运行。
- `Sources/BaClickMac/AppDelegate.swift`：
  - 每个叠层窗口设置 `sharingType = .none`。
  - 截图 UI 出现时：停止渲染，`alphaValue = 0`，`orderOut`。
  - 截图 UI 退出时：恢复 `alphaValue = 1`，重新启动渲染，`orderFrontRegardless`。
  - `startRenderTimer`、Space 切换恢复、显示器重建、强制置顶自愈、fullscreen 恢复、stall watchdog 都增加了截图 UI 期间的防重入判断。

验证结果（2026-12-06）：

- 叠层窗口的 `kCGWindowSharingState = 0`，屏幕上仍然可见。
- `screencapture -x -l <叠层窗口ID> overlay-shot.png` 失败，报 `could not create image from window`。
- `screencapture -x full-shot.png` 成功。
- 运行应用后执行 `open -a /System/Applications/Utilities/Screenshot.app`：
  - 应用日志出现 `[screenshot] built-in capture UI appeared`。
  - `CGWindowListCopyWindowInfo` 中叠层窗口消失。
  - 执行 `killall screencaptureui` 后日志出现 `[screenshot] built-in capture UI exited`，叠层窗口恢复。
- `NSWorkspace.didLaunchApplicationNotification` 对 `screencaptureui` 不触发（本机 macOS 26.5.2 实测），所以监控以 5 Hz 轮询为主，不依赖通知。

已知限制：

- 系统截图 UI 运行期间（包括 `⌘⇧5` 录屏）叠层会被隐藏，屏幕上暂时看不到特效。
- Snipaste 的窗口自动识别已确认不读 `sharingType`，很可能仍会命中叠层；区域截图是否排除叠层待用户实测。
- 在 Sidecar、AirPlay 等虚拟显示器上，`sharingType = .none` 的窗口可能连物理屏幕也不显示；本机只有内置屏，未验证。
- 当前 0.2 秒轮询可能晚于系统选择器的第一次命中测试；若实测第一次悬停会选中叠层，需要缩短轮询间隔或检测 layer 1498 的输入 shield。

### 测试

- `./build.sh`：通过。
- `./test.sh`：444 项通过，0 失败。
- 测试过程中发现日文词条 `upToDate` 自带 `v`，与 `upToDateLabel` 叠加后变成 `vv`，已顺手修复为与中英文一致的模板。

### 下一步

1. 请用户用 `⌘⇧4` + 空格实际点选一个普通应用窗口，确认能保存截图。
2. 请用户用 Snipaste 区域截图和窗口识别分别试一次。
3. 用户确认后提交到 fork，并决定是否推送、是否发 PR 到 upstream。

### 提交与待验证

- 本地提交：`feat: open settings on relaunch, stay out of screenshot picker`。
- 尚未推送到 `origin`，尚未向 upstream 发 PR。
- 已构建并启动 `build/BaClickMac.app`，等待用户手动验证系统窗口截图和 Snipaste。
