# 进展记录

按时间顺序追加。只记录已经发生的事实和明确的状态。

## 待用户许可的本机操作

以下事项会占用屏幕、抢焦点或改本机运行时配置。集中列在这里，等许可后一次做完。仓库内不要自行执行。

1. 退出旧进程后用`./build-app.sh`编`1.7.8`的`build/BaClickMac.app`再打开。启动后CPU应正常，特效应能看见。设置面板应显示`v1.7.8`。标题栏是玻璃，正文从红绿灯下方开始、不要叠上去，滚动也不要进标题栏，也不要额外遮罩。数值应是系统输入框、与滑块同一行且垂直居中。点窗口空白应能重新聚焦。⌘W应关闭设置面板。开关在右侧；窗口可被其他应用挡住。
2. 再测系统窗口截图：`⌘⇧4`加空格，叠层应立刻让出窗口栈（不要还能点到全屏叠层），能选中并保存下方应用窗口。截图结束后特效应尽快回来，不要再等约5秒。
3. 浅色底：粒子应接近原版，不要发脏发灰。深色底：尾迹默认应是青蓝色，不要发成深蓝。外发光仍允许轻微压暗。
4. 导入多个SVG：列表应能滚完；默认方向应正立；用旋转和尺寸做校准。
5. 关掉「粒子闪烁」，确认粒子只淡入淡出。
6. 改尾迹单色/渐变、粒子单色/颜色集/随机色相：单击色块应出现系统颜色选择器，hex输入应生效。SVG仍用文件原色。
7. 每个滑块旁输入具体数值，确认会夹到上下限。
8. 「检查更新」和「GitHub仓库」应打开`KafuuKion/ba-click-mac`。
9. 把某个应用加入「在以下应用运行时禁用」（文件选择或拖拽），启动该应用后特效应暂停，退出后恢复。面板里不应再有「强制置顶」。
10. 尾迹颜色和外发光颜色分开改，深色底上外发光应能单独变成别的颜色。
11. 粒子闪烁的持续和频率可调；关掉闪烁后这两个滑块应消失。
12. 圆盘、弧光、粒子的颜色/渐变/持续时间各自生效。
13. 尾迹、外发光、圆盘、弧光、粒子各自把颜色方式设为「颜色随机」，添加至少两种颜色并设不同概率；各部位应互不影响。未添加颜色时应回退默认。
14. 尾迹、外发光、圆盘、弧光设为「随机色相」。移动时尾迹和外发光相邻采样点之间应是渐变，不要跳色或插成灰。点击圆盘和弧光每次点击一种色相即可。
15. 随机色相默认应比1.7.0淡、不那么跳。饱和度/明度滑块生效。尾迹和外发光默认近距离采样点色差小；把变色间隔调到`1`后应恢复每个点独立抽色。
16. 随机色相尾迹应连续，折角处不要裂开。导入的SVG每项是一张卡片，细项间距和其他设置一致。
17. 鼠标甩很快时，尾迹将消失的一端仍应是连续细条，不要散成单点。
18. 设置里带滑块的项：行距应接近开关行，数值框与滑块同一行且垂直居中，各行数值框左右对齐。标题栏不要和表单主体看起来像两张卡片。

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

> 以上两条与轮询相关的限制已在 2026-12-06 晚的后续修复中处理：改为 20 Hz 检测 layer-1499 窗口，Snipaste 改用 layer 103。详见本文件末尾「第2项后续修复」。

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

### 第2项后续修复：恢复延迟、点击回放、Snipaste 识别（2026-12-06 晚）

#### 现象

1. 系统截图 UI 退出后，叠层要等约 5 秒才恢复。
2. 叠层隐藏期间的点击，会在恢复后集中播放一批特效。
3. Snipaste 用窗口识别时，选中的是全屏叠层，不是叠层下方的应用窗口；区域截图则正常。

#### 原因

- 旧的 `ScreenshotUIMonitor` 每 0.2 秒检查 `com.apple.screencaptureui` 进程是否存在。实测 UI 关闭后进程还会存活约 5 秒，并保留一个全屏 layer-24 窗口，所以恢复被拖后。
- `MouseMonitor` 的鼠标回调只对 `startRenderTimer()` 做了截图 UI 隐藏判断，`addClick()` 仍然把点击写进 `ParticleSystem.pendingClicks`。`ParticleSystem.update` 又把单帧时间差钳制在 33 ms，恢复后每帧补播一段，形成集中回放。
- Snipaste 的窗口检测按 `kCGWindowLayer >= 103` 跳过窗口。叠层默认 `.floating`（3），所以被当成候选窗口。

#### 实现

- `Sources/BaClickMac/ScreenshotMode.swift`
  - 改为 20 Hz 轮询 `CGWindowListCopyWindowInfo`。
  - 把「屏幕上可见、alpha > 0、layer >= 1498、进程的 bundle ID 是 `com.apple.screencaptureui` 或 `com.apple.screenshot.launcher`」的窗口算作截图 UI。
  - 另外把「`screencapture` CLI 的 layer-1499 shield 存在，且 UI agent 进程在运行」也算作活动。CLI shield 比 UI agent 自己的工具栏早出现，加这条可以更早隐藏；要求进程在运行，避免残留 shield 永久隐藏。
  - 忽略 UI 进程的 layer-24 窗口。
- `Sources/BaClickMac/AppDelegate.swift`
  - 新增 `acceptsEffectInput`：特效开关、电源状态、截图 UI、全屏隐藏四者都允许时才接收输入。
  - 所有鼠标回调、点击循环、`addClick`、渲染循环都改用这个判断。
  - 隐藏时调用 `particleSystem.clear()` 并设置 `screenDirty = true`，恢复后补一帧空画面，不重放旧点击。
  - 叠层窗口层级从 `.floating`（3）改为 `NSWindow.Level(rawValue: 103)`；`isFloatingPanel = true` 会重置层级，所以赋值放在它之后。
  - 全屏隐藏路径也清空粒子，避免同类回放。
- `Sources/BaClickMac/SettingsPanel.swift`
  - 只更新注释：面板层级 2 仍低于叠层，不再写死「叠层是 floating」。

#### 验证

- 用 50 Hz 探针记录系统截图 UI 的完整时间线：

```
0.440s  screencapture layer-1499 shield 出现
0.521s  screencaptureui 进程出现
0.823s  叠层被移出屏幕
2.363s  layer-1499 shield 消失
2.422s  叠层恢复到 layer 103
```

- 恢复延迟约 60 ms，且此时 `screencaptureui` 进程仍在运行，说明不再依赖进程生命周期。
- 真实应用在 layer 103 下用 Snipaste 窗口识别，光标停在 OpenCode 窗口上，向 Snipaste 发 Escape 结束 Snipper；日志为 `Screenshot (8, 39, 1280 x 800)`。用 `CGWindowListCopyWindowInfo` 核对，是 OpenCode 的窗口，不是全屏。
- 动态升层实验：Snipper 出现后再从 3 升到 103，Snipaste 没有完成截图。说明必须在 Snipper 打开前就位于 103，不能在截图过程中临时升层。
- `./test.sh`：458 项通过，0 失败。
- `./build.sh`、`./build-app.sh`：通过。

#### 已验证的副作用与限制

- 叠层常驻 layer 103，会显示在菜单栏（24）和 Dock（20）之上。Snipaste 的跳过阈值是 103，不存在既高于 Snipper 的 102、又低于菜单栏的层级，所以这是不修改 Snipaste 时的取舍。
- 当前检测把 CLI shield 加 UI 进程也算作活动，但叠层从 shield 出现到真正移出窗口栈，实测仍有约 0.38 秒的间隔（含窗口服务器的合成延迟）。上一轮用户实测窗口截图正常；如果后续发现第一次悬停会选中叠层，需要再提前检测，或改为在快捷键层面预判。
- 临时升层不可行，原因见上。
- 2026-12-06：用户确认接受常驻 layer 103，包括特效显示在菜单栏和 Dock 之上的副作用。

#### 测试辅助记录

- `CGEvent.postToPid` 向 `screencaptureui` 发 Escape，这一轮没有关闭 UI；全局 Escape（`CGEvent.post(tap: .cghidEventTap)`）可以关闭。
- 因此自动化测试只在确认 layer-1499 shield 存在时发全局 Escape，避免按键落到前台编辑器。Snipaste 的 Snipper 仍用 `CGEvent.postToPid(507, Escape)`，只影响 Snipaste。
- 本轮测试中，合成的鼠标点击（`CGEvent.post` 和 `CGEvent.postToPid` 都试过）没有触发 Snipaste 截图。测试不能用合成点击判断窗口识别是否成功；改用向 Snipaste 进程发 Escape 结束 Snipper。Escape 会按当前检测到的窗口保存，`Screenshot` 日志里的范围就是检测结果。

## 2026-12-07

### 追加需求记录

- 用户追加4条 BA Click 需求，已在 `docs/requirements.md` 第5节按原话留档，编号为5至8，避免和原有1至4混淆。
- 本轮只记录，不实现。待确认问题见 `docs/requirements.md` 5.4。
- 用户要求：后续仅在绝对必要时发送截图快捷键，因为需要并行使用这台Mac。

### Snipaste维护已移出本fork（2026-12-07）

Snipaste热键守护和调色板不属于本fork。已从版本库取消跟踪，仅本机`snipaste/`（gitignore）。BA Click叠层常驻layer 103、`sharingType = .none`，以及`docs/research.md`里对Snipaste检测器的调研，仍是本仓库第2项的内容。

### 已从fork历史清除snipaste/（2026-12-07）

已用`git filter-repo --invert-paths --path snipaste/ --prune-empty always`从全部历史删除路径`snipaste/`，并用`git push --force-with-lease`推到`origin/main`。没有向`upstream`推送。本机磁盘上的`snipaste/`已从仓库外备份拷回，仍被gitignore。`git log --all -- snipaste`为空。第1/2项和第5至8项的功能提交仍在。

改写前`origin/main`为`3f345d9032324547c751231275e46f5adc8a1f03`。改写前曾含`snipaste/`路径的提交（hash改写后已变，下列为对照）：

| 改写前 | 说明 |
|---|---|
| `a364a267edcdfa0f388069532b1ba449f785bd27` | 首次写入`snipaste/` |
| `d3bcc7ef8b354e7a8d49a1aa550c1446938a12d2` | 调色板复测 |
| `3f85d17e52dc9cfb2766e9fb1948062340204513` | 色板编辑器 |
| `19bba2b7ba6f7aa947bc748037a75c4628d2b927` | palette脚本 |
| `ffc8291` | 文档里写过运维待办 |
| `3f345d9032324547c751231275e46f5adc8a1f03` | 取消跟踪（改写前HEAD） |

### 第1、2项已推送到origin（2026-12-07）

- `git push origin HEAD`：`3f3a502..3f85d17`，`main`与`origin/main`同步。
- 包含第1、2项实现与验证，以及2026-12-07的BA Click需求记录。没有向`upstream`推送，没有开PR。
- 第1、2项不重做。常驻layer103已由用户确认，本轮保持。
- 第5至8项的待确认问题按「不等确认」的默认决策执行，见`docs/requirements.md` D9。实现顺序：5→7→8→6。

### 第5项：点击效果最小范围（2026-12-07）

- 「点击效果大小」对应`clickScaleBinding()`，同时写入`diskScale`/`ringScale`/`shardScale`，放缩圆盘、弧光、碎片。
- 滑杆下限从`0.4`改为`0.08`（`0.4 × 20%`），上限仍为`1.6`。常量放在`FXSettings.clickScaleMin`/`clickScaleMax`。
- 默认值仍是`0.8`，已有配置不迁移。
- 单元测试覆盖：新下限是旧下限的20%、上限不变、绑定可写成`0.08`。`./test.sh` 465项通过；`./build.sh`通过。
- 未启动GUI。滑到最低时的视觉确认见本文件开头清单第3条。

### 第7项：全局三角粒子大小（2026-12-07）

- 新增设置`triangleScale`，默认`1.0`，面板滑杆`0...4`。
- 只在绘制时乘到碎片尺寸（`ParticleSystem.shardDrawSize`），不改生成时的速度和散开半径，也不改圆盘/弧光。
- `clickScaleBinding()`仍同时写`diskScale`/`ringScale`/`shardScale`，但不写`triangleScale`，两者独立。
- 第6项每个SVG的尺寸百分比将以`triangleScale = 1.0`为100%基准。
- 未启动GUI。视觉确认见本文件开头清单第4条。

### 第8项：尾迹外发光白底不变暗（2026-12-07）

- 原因：不是缺additive pass。halo把深蓝写成非0 alpha后，窗口src-over到白底会压暗。分析见`docs/research.md`第7节。
- 改动：`bloom_add_fragment`返回alpha 0；additive管线alpha为`Zero/One`，不抬窗口alpha。无新pass、无屏幕录制。
- 单元测试覆盖：旧src-over会压暗白色、新alpha 0不会、黑底上仍有光、shader源码含`float4(n * a, 0.0)`。
- 未启动GUI。白底/深色底观感和帧率见本文件开头清单第5条。

### 第6项：SVG主题替换三角粒子（2026-12-07）

- 新设置`themeAssets`。文件复制到`~/Library/Application Support/BA Click/themes/<uuid>.svg`，不进git。
- 抽样：只在`enabled && probability > 0`的项里按权重归一化；全部禁用或没有项时`themeId`为nil，绘制走原三角贴图。
- 尺寸：`triangleScale * (sizePercent / 100)`。SVG保留原色，不乘BA粒子色，不解释SVG内部动画。
- 设置面板：导入走`NSOpenPanel`（sheet，不`activate`应用）。可禁用和移除。测试不打开真实面板，用`ThemeLibrary.importSVGs(from:)`。
- 「恢复默认设置」保留已导入主题，和点击统计一样当作用户库而不是调参。
- 未启动GUI。导入、替换、概率、尺寸、回退三角的视觉确认见本文件开头清单第6条。

### 第3、4项：本轮不接着做（2026-12-07）

- 第5至8项已实现并推送到origin。
- 第4项超高采样率：不实现。可行性已写在`docs/research.md`第4节，不再重做调研。
- 第3项配色修改、第4项拖尾长度：没有余力完整做完，不半做。列为当前待办。

#### 当前待办

1. 第4项：拖尾长度可调。不要做超高采样率。

### 版本号规则（2026-12-07）

用户要求：每加一组新功能把版本号加`.1`；bug修复和版本内迭代加`.0.1`。原文和口径见`docs/requirements.md`第6节。

- `1.1.0`：第1、2项
- `1.1.1`：截图恢复、回放、layer 103、日文重复v
- `1.2.0`：第5至8项
- `1.3.0`：验收修复（窗口截图检测、白底可见性、SVG列表/朝向）加配色、闪烁开关、SVG旋转、粒子改名
- `1.4.0`：按应用禁用、颜色选择器/hex、滑块数值；粒子恢复原版渲染；尾迹青蓝；更新地址改本fork；删除强制置顶
- `1.5.0`：尾迹和外发光分开配色；粒子闪烁持续/频率；点击圆盘、弧光、粒子的颜色/渐变/持续时间
- `1.6.0`：颜色随机；尾迹/外发光/圆盘/弧光/粒子各自独立色盘和概率
- `1.7.0`：尾迹/外发光/圆盘/弧光随机色相；尾迹与外发光采样点之间渐变连接
- `1.7.1`：随机色相可调饱和度与明度；尾迹/外发光按采样点间隔缓变
- `1.7.2`：尾迹折角连上；随机色相默认0.15/1.00；变色间隔上限1000；设置面板分组、开关右对齐、普通窗口层级
- `1.7.3`：快移尾迹尾端补点；系统窗口截图用进程早信号并把叠层先降到桌面层；滑块行距收紧、数值与滑块对齐
- `1.7.4`：设置窗口标题栏与主体连成一块；滑块数值框垂直居中
- `1.7.5`：去掉标题栏下留白；点击窗口空白可聚焦；数值框改为plain居中
- `1.7.6`：滑块数值改用系统NSTextField；标题栏渐进模糊；拖尾尾端宽度保底
- `1.7.7`：标题栏改为系统材料加渐变遮罩，修复启动CPU占满
- `1.7.8`：标题栏保留整窗玻璃且内容从下方排；数值改系统TextField；设置面板⌘W关闭；拖尾急弯斜接限位

### 2026-12-07用户验收（同日稍后）

用户原话逐项：

1. 系统窗口截图时叠层未隐藏，拖尾仍可见，选择器被叠层抢占，无法截到目标窗口。失败。
2. Snipaste区域截图不含点击特效和拖尾。通过。
3. 点击大小下限。通过。
4. 三角粒子大小。通过。
5. 白底时外发光和点击效果被混合成白色，看不见。要求改算法，白底上要可见，允许部分压暗，主要避免颜色显得脏。
6. SVG导入成功，列表被截断；需要每项旋转和尺寸校准；导入的SVG是倒的。
7. 新增开关：禁用粒子闪烁。
8. 设置中「三角粒子」改为「粒子」。
9. 颜色和主题部分直接开始做。

已实现为`1.3.0`。视觉再测见本文件开头清单。

### 2026-12-07 1.4.0（同日稍后）

用户原话：

1. 双击颜色目前不出现系统颜色选择器。也需要允许用户直接指定hex颜色。
2. 目前在浅色背景下，粒子反而显得比较脏/灰暗，需要恢复原版渲染方式；尾迹的默认颜色也成为了深蓝色，不是原版或当前版本在深色背景下的青蓝色，这部分不要求恢复原版渲染方式，但需要调整。
3. 各滑块都需要允许具体数值输入
4. 自动检测更新和GitHub仓库的目标都需要是这个fork
5. 也看下，当前「强制置顶」这个开关是否仍然有用。如果无用，可删除。
6. 另外加一个列表：在以下应用运行时禁用。允许用户直接用系统文件选择，或者直接拖拽应用进到列表。

实现选择：

- 覆盖层已常驻layer 103，高于Dock（20）和菜单栏（24）。强制置顶只剩锁屏等私有SkyLight路径，和截图隐藏容易打架，已删除。`SkyLightSpace.swift`移到`__deprecated/`。
- 粒子窗口片元去掉`desktopVisibleTint`，恢复原版`linearToSrgb`。尾迹窗口片元同样去掉该tint（不是恢复加色混合）；bloom仍src-over，混色回到`(0.6, 0.9, 1.0)`。
- 颜色用`NSColorWell`：accessory应用下SwiftUI `ColorPicker`打不开系统面板。选色时短暂把`activationPolicy`改成`.regular`。
- 更新地址改为`KafuuKion/ba-click-mac`。Homebrew cask仍是上游tap，未改。
- 按应用禁用按bundle id匹配正在运行的应用，和电源开关一样只暂停特效，不改叠层层级。

`./test.sh` 743项通过。`./build.sh`通过。未启动GUI。视觉和拖拽/文件选择见本文件开头清单。

### 2026-12-07 1.5.0（同日稍后）

用户原话：

1. 允许单独指定尾迹和外发光的颜色和渐变；
2. 允许修改粒子闪烁的持续时间和闪烁频率；
3. 允许指定点击效果各部分的颜色、渐变、持续时间

实现选择：外发光只改bloom叠回染色，不单开第二条bloom。闪烁持续按寿命比例，频率按窗口内闪的次数。粒子持续时间只改点击炸开的碎片。

`./test.sh` 858项通过。未启动GUI。视觉验收见本文件开头清单第10至12条。

### 2026-12-07 1.6.0（同日稍后）

用户原话：

> 补一个先前未完成的需求：颜色随机。需要允许用户预设几种颜色，给每种颜色分配概率。颜色随机需要允许每一种需要颜色的地方都单独配置

实现选择：五个颜色部位各自一份`[WeightedColor]`。概率0至100，抽样归一化。粒子每颗独立抽；圆盘/弧光每次点击各抽一次；尾迹每个路径点抽一次；外发光在点击时重抽，或在一段尾迹从空开始时抽一次并保持到该段消失。旧粒子颜色集hex数组和`palette`模式仍能读入。SVG仍用文件原色。

`./test.sh` 911项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第13条。

### 2026-12-07 1.7.0（同日稍后）

用户原话：

> 弧光、圆盘、外发光、尾迹能否都添加随机色相的选项？
> 对于尾迹和外发光，能否让两个随机色相的采样点之间的连线用对应的渐变连接？

实现选择：随机色相加到尾迹/外发光/圆盘/弧光。尾迹每个路径点抽色相，相邻点按色相圆弧细分渐变。外发光同样每点独立抽，HDR尾迹用外发光色并渐变连接；bloom叠回不再整屏染成单色。圆盘和弧光每次点击抽一次。颜色随机仍用RGB连接相邻点。

`./test.sh` 928项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第13至14条。README已写明本fork相对上游的差异，并给出与`HarryHello/ba-click-mac`的compare链接。

### 2026-12-07 1.7.1（同日稍后）

用户原话：

> 小版本修改：
> 1. 所有随机色相需要允许用户指定明度和饱和度。现在的默认设置太跑马灯了，观感不佳。
> 2. 尾迹和外发光的随机色相，需要默认避免距离很近的点存在很大的颜色差异，并允许用户指定这个平缓程度（距离多少采样点才改一次颜色）

实现选择：五个颜色部位各自饱和度/明度，默认`0.40`/`0.90`。尾迹和外发光另有变色间隔（默认`8`个采样点改一次目标色相，中间按色相圆弧插值）。圆盘、弧光、粒子每次仍独立抽一次。

`./test.sh` 981项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第15条。

### 2026-12-07 1.7.2（同日稍后）

用户原话：随机色相尾迹大量断点要连上；变色间隔上限1000；默认饱和度0.15、明度1.00；开关右对齐并加大间距；导入SVG细项用卡片包住；设置窗口第一行不要空着，按Liquid Glass重排；窗口不保持最前。

实现选择：尾迹折角斜接，相邻段共用边。设置改为系统标题栏加分组Form，层级`.normal`。随机色相默认`0.15`/`1.00`。

`./test.sh` 1002项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1、15、16条。

### 2026-12-07 1.7.3（同日稍后）

用户原话：鼠标很快时尾迹将消失的一端仍散成单点；系统窗口截图仍然选中叠层；带滑块的配置项间距过大，数值输入和滑块不对齐。

实现选择：快移时在采样点之间补点，长段再切片。截图在`screencapture`进程出现时把叠层降到桌面层，截图期间禁止Space通知把叠层抢回。滑块行固定三列并收紧行高，避免Grouped Form把滑块拆成上下堆叠。

`./test.sh` 1029项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1、2、17、18条。

### 2026-12-07 1.7.4（同日稍后）

用户原话：窗口标题栏和主体割裂；数值输入框是下对齐，没有中间对齐。

实现选择：透明标题栏加`fullSizeContentView`，去掉分隔线和主体单独圆角，玻璃铺满整窗。数值框放进固定高度盒子里垂直居中。

`./test.sh` 1029项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1、18条。

### 2026-12-07 1.7.5（同日稍后）

用户原话：标题栏下方仍然有异常留白；设置窗口失去焦点后点击窗口范围内无法重新得到焦点，必须点击实际配置项；数值仍然在下对齐。

实现选择：去掉第二层标题栏inset和Form滚动区顶部边距。`becomesKeyOnlyIfNeeded`关掉，点Form空白也会`makeKey`。数值改成plain输入加自绘圆角底。

`./test.sh` 1029项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1条。

### 2026-12-07 1.7.6（同日稍后）

用户原话：数值出框，不要在不合理结构上继续修补；标题栏要Liquid Glass体系内的模糊，不要简单重叠，可以的话用渐进模糊；拖尾断线仍在。

实现选择：数值改成系统small圆角`NSTextField`。标题栏用窗内`variableBlur`加从上到下的半径遮罩，没有该滤镜时退回渐变遮罩。拖尾尾端宽度保底1pt，淡出改走alpha。

`./test.sh` 1037项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1、17、18条。用户随后报告1.7.6启动即CPU占满、看不到特效。

### 2026-12-07 1.7.7（同日稍后）

用户原话：这一版启动就CPU占满100%，无法看到效果；渐进模糊成本如果非常高，可以用更简单的模糊。

实现选择：去掉`variableBlur`和`updateLayer`里反复写滤镜。标题栏改用系统`headerView`材料加渐变`maskImage`，只在高度变化时更新。

`./test.sh` 1037项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1条。

### 2026-12-07 1.7.8（同日稍后）

用户原话：拖尾仍偶发断线；数值框是直角矩形且偏长；遮罩不规范不如普通标题栏，或只要内容不叠到标题栏；标题栏可以保留玻璃的同时内容从下方开始排。

实现选择：去掉标题栏遮罩。整窗玻璃加透明标题栏，Hosting只补缺失的标题栏safe area。数值改成44×20连续圆角胶囊。拖尾急弯斜接长度上限2。

`./test.sh` 1034项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1、17、18条。用户随后报告1.7.8仍重叠、数值未对齐。

### 2026-12-07 1.7.8（同版本再修）

用户原话：1.7.8还是重叠，数值也未对齐，同版本号修改；参照BalloonSpace设置面板的实现。随后澄清：实现指数值框，不是窗口本身。

实现选择：窗口仍是整窗玻璃加透明标题栏。`additionalSafeAreaInsets`挡不住Form滚进标题栏，改为Hosting只占`contentLayoutRect`。数值丢掉自绘胶囊，改成BalloonSpace那种系统SwiftUI `TextField`（标题、滑块、输入框同一HStack，只定宽度）。

`./test.sh` 1032项通过。`./build.sh`通过。未启动GUI。用户随后确认标题栏重叠和数值框对齐已修好，并要求设置面板支持⌘W、版本留在1.7.8、更新文档后推送。

### 2026-12-07 1.7.8（同版本再修：⌘W）

用户原话：设置面板需要支持⌘W关闭；确认窗口和数值框问题已修复，可推送。随后要求版本留在1.7.8。

实现选择：辅助程序没有File菜单，系统关闭快捷键不会落到面板。识别纯⌘W，仅当设置面板是key window时`performClose`。`performKeyEquivalent`加本地按键监视，避免非激活面板吃不到快捷键。

`./test.sh` 1037项通过。`./build.sh`通过。未启动GUI。视觉验收见本文件开头清单第1条。
