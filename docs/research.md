# 调研记录

本文件保存可查证的事实、来源链接和本机实验记录。推测会明确标注。

## 1. 系统截图窗口选择器与叠层窗口

### 1.1 `NSWindow.sharingType`

本机 SDK 头文件原文（`/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/System/Library/Frameworks/AppKit.framework/Headers/NSWindow.h`）：

> `-setSharingType:` specifies whether the window content can be read from another process. The default sharing type is `NSWindowSharingReadOnly`, which means other processes can read the window content (eg. for window capture) but cannot modify it. If you set your window sharing type to `NSWindowSharingNone`, so that the content cannot be captured, your window will also not be able to participate in a number of system services, so this setting should be used with caution.

Apple 文档：https://developer.apple.com/documentation/appkit/nswindow/sharingtype

结论：`sharingType = .none` 能阻止其他进程读取窗口内容，但不能保证系统截图窗口选择器不命中该窗口。

### 1.2 真实案例：`sharingType = .none` 的叠层仍被选择器命中

- 仓库：https://github.com/vorssaint/vorssaint-utils
- Issue：https://github.com/vorssaint/vorssaint-utils/issues/4117
- 标题：Extra Brightness overlay breaks macOS window-capture selection (⇧⌘4 + Space)

Issue 描述与本项目遇到的现象一致：全屏叠层打开后，`⇧⌘4` 再按空格，系统只高亮叠层，无法选择下方应用窗口。

Issue 评论中的关键事实（用户 `mysticbob`）：

> From the source: ExtraBrightnessService.showOverlay creates two windows ... at CGShieldingWindowLevel with sharingType = .none. The system window picker treats them as the window under the cursor, then can't capture them.

另一位评论者 `tejasgadhia` 报告 CleanShot X 的窗口截图模式同样会被全屏叠层挡住，并给出 `CGWindowListCopyWindowInfo` 中叠层位于 layer `2147483628` 的观察。

结论：即使叠层设置了 `sharingType = .none`，系统窗口选择器仍会把它当作鼠标下方窗口，随后截图失败。仅靠 `sharingType` 不能解决第2项。

### 1.3 `sharingType = .none` 的实际捕获行为

- MonitorControl PR：https://github.com/MonitorControl/MonitorControl/pull/1877
- 标题：Exclude software-dimming overlay windows from screen capture

PR 正文说明：

> These windows are display-only chrome; excluding them from capture does not change what the user sees on screen — the display stays visibly dimmed, but captures are taken from the content underneath.

并给出验证：设置 `sharingType = .none` 后，`kCGWindowSharingState` 从 `1` 变为 `0`，`screencapture` 不再包含遮罩，而是透出下方内容。

本机实验（2026-12-06，macOS 26.5.2，Apple M5）：

- 创建两个普通窗口，一个 `sharingType = .readOnly`，一个 `.none`。
- `CGWindowListCopyWindowInfo`：共享窗口 `kCGWindowSharingState = 1`，私有窗口 `= 0`。
- `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)`：两个窗口都仍出现在列表中。说明 ScreenCaptureKit 的窗口清单不按 `sharingType` 过滤。
- `screencapture -x -l <共享窗口ID> out.png`：成功，得到 576×520 图片。
- `screencapture -x -l <私有窗口ID> out.png`：失败，报 `could not create image from window`。

结论：`sharingType = .none` 能让窗口内容不被捕获，但窗口仍可能出现在窗口清单和选择器命中测试中。

### 1.4 系统截图 UI 进程

本机读取的 Info.plist：

- `/System/Library/CoreServices/screencaptureui.app`
  - `CFBundleIdentifier = com.apple.screencaptureui`
  - `LSUIElement = 1`
- `/System/Applications/Utilities/Screenshot.app`
  - `CFBundleIdentifier = com.apple.screenshot.launcher`

系统日志中可以看到 `screencaptureui` 进程启动、check-in、退出。示例（2026-12-06 18:46:38）：

```
screencaptureui[51653] CHECKIN: pid=51653
screencaptureui[51653] CHECKEDIN: ... uiElement=1 ...
```

推测：系统截图快捷键（⌘⇧4／⌘⇧5）会启动或复用 `com.apple.screencaptureui`。这一点需要在实现后用实际快捷键验证。已确认的事实是：该 bundle 存在、bundle id 如上、`LSUIElement = 1`。

## 2. 可选的实现路线

### 路线A：只设置 `sharingType = .none`

- 不能解决第2项。见 1.2。
- 可以作为辅助手段，保证叠层不进入截图和录屏。

### 路线B：系统截图 UI 运行时临时隐藏叠层

- 监听 `com.apple.screencaptureui` 的启动和退出（`NSWorkspace` 通知 + 轮询兜底）。
- 它存在时把叠层 `orderOut` 或 `alphaValue = 0`，退出后恢复。
- 优点：直接避免选择器命中叠层，窗口截图恢复正常。
- 风险：隐藏有延迟。需要确认 UI 启动到用户移动鼠标选择窗口之间的时间足够。
- 副作用：截图 UI 打开期间看不到特效；如果同时设置 `sharingType = .none`，全屏截图和录屏里也不会出现特效。

### 路线C：私有 API 给窗口打「不参与窗口选择」标记

- 未找到可靠、公开的窗口标记可以让窗口在选择器中被跳过。
- 不采用。若后续找到可验证的私有 API，再评估。

## 3. 第4项「采样频率高于显示器刷新率」的初步可行性

待补充。需要阅读 `MouseMonitor.swift`、`AppDelegate.startRenderTimer`、`ParticleSystem` 的采样与插值逻辑后再下结论。

## 4. 第4项「采样频率高于显示器刷新率」可行性

### 4.1 当前实现

- `MouseMonitor.swift` 用 `NSEvent.addGlobalMonitorForEvents` 监听鼠标事件，但回调只调用 `startRenderTimer()` 唤醒渲染循环，不直接记录位置。
- `AppDelegate.renderTick()` 每个渲染 tick 调一次 `NSEvent.mouseLocation`，再调用 `ParticleSystem.addTrailPoint`。
- 渲染 tick 由 `CADisplayLink` 驱动，频率由设置里的 `refreshRate` 决定（24–240）。因此当前采样频率等于绘制频率，最多等于显示器刷新率或配置值。
- `ParticleSystem.addTrailPoint` 内部用 `CACurrentMediaTime()` 给每个点打时间戳，按最小距离去重，并把相邻点的位移交给碎片生成。`Renderer.appendTrail` 用每个点的时间戳计算尾部宽度衰减。多个点在同一帧内加入不会破坏渲染，反而能让曲线更细。

### 4.2 可行的实现路径

1. **事件驱动采样**：在 `MouseMonitor` 的 `mouseMoved` / `mouseDragged` 回调里直接把 `NSEvent.mouseLocation` 交给 `ParticleSystem.addTrailPoint`，不再等渲染 tick。这样采样率等于事件投递率。
2. **关闭鼠标事件合并**：`NSEvent.mouseCoalescingEnabled` 默认是 `true`，系统会把高频鼠标移动合并到较低频率。设为 `false` 可以获得更密集的 `mouseMoved` 事件。本机 SDK 头文件 `NSEvent.h` 第 409–411 行：
   > Enable or disable coalescing of mouse movement events, including mouse moved, mouse dragged, and tablet events. Coalescing is enabled by default.
   Apple 文档：https://developer.apple.com/documentation/appkit/nsevent/ismousecoalescingenabled
3. **采样率上限与队列**：加一个可配置上限（例如 60 / 120 / 240 / 500 Hz），超过上限的事件按时间丢弃或合并，避免 1000 Hz 游戏鼠标把主线程压满。渲染仍在显示器刷新率，采样只影响轨迹点的密度。
4. **渲染侧限流**：`Renderer.appendTrail` 对每个点生成 6 个顶点，点多时顶点数线性增长。需要给 trail 点数设上限（例如按生命周期和最大采样率计算），超过时丢弃最旧的点。

### 4.3 限制与风险

- 高于刷新率的采样只能让轨迹曲线更平滑、减少快速移动时的折线感，不会提高屏幕上的帧率。
- `NSEvent` 全局监听的事件投递率受系统、鼠标硬件、主线程负载影响。关闭合并后实际能到多少 Hz 需要在本机用日志测量，不能只看硬件标称值。
- 主线程同时承担渲染提交和事件处理。采样频率过高会与渲染争抢主线程，可能反而增加掉帧。建议默认关闭，作为高级选项，并带上限。
- 备选方案是用 `CGEvent.tapCreate` 在 `.cgHIDEventTap` 读取原始事件，但需要辅助功能/输入监控权限，复杂度更高。当前 `NSEvent` 方案足够验证可行性。

### 4.4 结论

技术上可行，推荐实现为「事件驱动采样 + 可配置上限 + 关闭鼠标合并」，默认保持现状。需要实测不同鼠标和不同上限下的主线程开销，再决定默认值。

## 5. 其他本机事实

- Snipaste 实际 bundle id 是 `com.Snipaste`，不是 `com.snipaste.mac`。安装路径 `/Applications/Snipaste.app`。
- AppKit 的 `sharingType = .none` 会让窗口的 SkyLight tags 多出 `1 << 21`（本机对比：共享窗口 `0x0000200100482001`，私有窗口 `0x0000202100482001`）。这只是实现细节，不能解决窗口选择器命中问题。

## 6. 补充调研：窗口选择器是否读 sharingType

以下结论来自并行调研 agent 的本地二进制检查和公开源码，用于补充第1、2节。

### 6.1 没有「可见但不参与选择器」的公开或私有标记

- NUIKit 的私有头文件列出了已知窗口 tag：`kCGSAvoidsCaptureTagBit`、`kCGSIgnoreForExposeTagBit`、`kCGSHiddenTagBit` 等。
  https://github.com/NUIKit/CGSInternal/blob/master/CGSWindow.h
- 其中没有任何 tag 被描述为「跳过截图窗口选择器」。
- `CGSSetWindowCaptureExcludeShape` 会改变捕获到的像素区域，不改变选择器资格；Electron 使用它曾被 App Store 拒绝。
  https://github.com/electron/electron/issues/49616
- 本地探针把浮层设置 `1<<38`（`kCGSAvoidsCaptureTagBit`）后，`screencapture -l` 仍能捕获；只有 `sharingType = .none` 能让捕获失败。没有证据表明该 tag 影响选择器。

### 6.2 `screencaptureui` 的导入符号

对 `/System/Library/CoreServices/screencaptureui.app/Contents/MacOS/screencaptureui` 执行 `nm -u` / `otool -L`：

- 导入 `CGSCopyWindowsWithOptionsAndTags`、`CGSGetWindowTags`、`CGSGetWindowLevel`、`SLSGetWindowFrameBounds`。
- 不导入 `CGWindowListCopyWindowInfo`、`CGSGetWindowSharingState`、`AXUIElementCopyElementAtPosition`、ScreenCaptureKit。
- 推断：它自己从 WindowServer 的窗口列表、tag、bounds 构建候选窗口，不读 `sharingType`，也不做 Accessibility 命中测试。这解释了为什么 `sharingType = .none` 不能阻止选择器命中。

### 6.3 其他应用的同类处理

- vorssaint：通过检测 WindowServer layer 1498 的输入 shield 判断选择器是否活动，然后 `orderOut` 覆盖层。
  https://github.com/vorssaint/vorssaint-utils/pull/4136
- HyprMac：选择器命中测试会在光标停留期间保持同一个窗口；0.5 秒轮询有时太晚，fork watch 比覆盖层早 60–100ms 触发。
  https://github.com/zacharytgray/HyprMac/pull/74
- Snowhush：同样在截图选择器活动时 `orderOut` 覆盖层。
  https://github.com/mbezruchko/Snowhush/pull/73
- ChatGPT 全屏透明窗口也报告过破坏「Capture Selected Window」。
  https://github.com/openai/codex/issues/64513

结论：`orderOut` 是当前公开可用的可靠做法；时序是主要风险，检测越早越好。

### 6.4 Snipaste 的窗口识别

对 `/Applications/Snipaste.app/Contents/MacOS/Snipaste`（bundle id `com.Snipaste`，版本 2.11.3）执行 `nm -u`：

- 导入 `CGWindowListCopyWindowInfo`、`CGWindowListCreateDescriptionFromArray`、`kCGWindowAlpha`、`kCGWindowBounds`、`kCGWindowIsOnscreen`、`kCGWindowLayer`、`kCGWindowName`、`kCGWindowOwnerName`、`kCGWindowOwnerPID`。
- 不导入 `kCGWindowSharingState`、`CGWindowListCreateImage`、ScreenCaptureKit。
- 字符串包含 `WindowDetector_mac`、`ThreadedWindowDetector`、`updateWindowPicker`。
- 推断：Snipaste 的窗口自动识别基于 `CGWindowList`，不读 `sharingType`。因此 `sharingType = .none` 不能阻止 Snipaste 的窗口识别命中叠层。
- Snipaste 的区域截图是否仍能排除叠层，取决于它取像素的方式。它不导入 `CGWindowListCreateImage`，可能走显示捕获，窗口服务器的合成结果应排除 `sharingType = .none` 的窗口；需要实际测试。

### 6.5 对当前实现的影响

- 系统截图 UI 的隐藏方案是必要的，方向正确。
- 当前 0.2 秒轮询可能比选择器第一次命中测试晚。如果用户实测发现第一次悬停选中了叠层，需要缩短轮询间隔，或改为检测 layer 1498 的 shield。
- Snipaste 的窗口识别可能仍会命中叠层。若用户需要，可以再加「Snipaste 截图时隐藏叠层」的检测，但需要先确认 Snipaste 截图窗口的特征。
