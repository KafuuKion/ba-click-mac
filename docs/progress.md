# 进展记录

按时间顺序追加。只记录已经发生的事实和明确的状态。

## 待用户许可的本机操作

以下事项会占用屏幕、抢焦点或改本机运行时配置。集中列在这里，等许可后一次做完。仓库内不要自行执行。

1. 用`⌘⇧4`加空格点选一个普通应用窗口，确认系统窗口截图能保存，选中的不是BA Click叠层。
2. 用Snipaste做一次区域截图，确认画面不含点击特效和拖尾。
3. 下次登录后执行`$HOME/Library/Application Support/SnipasteHotkeyGuard/guard.sh --check`，确认输出为`registered`，并查看`~/Library/Logs/SnipasteHotkeyGuard.log`没有多余重启。
4. Snipaste色板：打开環境設定→インターフェース→第三子页，把粉色改为`#FCC1E0`并Apply。退出Snipaste后确认`~/.snipaste/config.ini`写出`[Interface] palette`，备份该值。做一次文字标注，确认自动边框仍然可见。Paster快速条可能仍是默认色，以完整色板为准。
5. 第5项视觉确认：把「点击效果大小」滑到最低，确认圆盘、弧光、碎片约为原先最小尺寸的20%，上限看起来不变。
6. 第7项视觉确认：拖「三角粒子大小」，确认只改变碎片/三角，圆盘和弧光不变；与「点击效果大小」叠加符合预期。
7. 第8项视觉确认：白底（浅色网页或空白文档）上拖尾外发光不再把背景压暗；深色背景上发光仍然可见。无法在不启动GUI时测帧率，本机同时看一下是否明显掉帧。
8. 第6项视觉确认：在设置面板导入若干SVG，确认替换三角粒子（不是叠加）、启用/禁用、概率、尺寸百分比生效；全部禁用后回退三角。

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

### Snipaste 维护

- 热键守护脚本已安装到 `~/Library/Application Support/SnipasteHotkeyGuard/guard.sh`，登录项已改为执行该脚本。健康实例不重启、停止实例可拉起、Automator 端到端测试均通过；真实登录周期待验证。
- 调色板：已逆向 `Interface/palette` 的 base64 + qCompress + QDataStream 格式，并做过写入实验。配置能被解析和回写，但 Paste 窗口的快速预设条仍显示默认色，说明该键不驱动可见预设。可见粉色实测为 `#FFAEC9`。
- 脚本、配置基线、格式说明和状态已归档到 `snipaste/`，不包含截图、日志等缓存。
- 详情见 `snipaste/README.md` 和 `snipaste/palette-format.md`。

### Snipaste 调色板追加实验（同日）

- 用与 Snipaste 自身一致的 2 行 × 10 色格式复测：20 格全写 `#FF0000`，重启后配置保留，Paste 预设条仍显示默认 20 色。确认可见预设条不读 `Interface/palette`。
- 二进制复扫：20 个默认色不以 RGB/BGR 三字节、`0xAARRGGBB` LE/BE 四字节或字符串存在，反汇编中也没有对应立即数；默认色在运行时构造。
- 发现 Paster 工具条第 5 个图标为当前色方块，帮助文档把自定义颜色指向「bigger color button」；语言资源有「Click or drag the color buttons to customize the palette.」，色板自定义交互待验证。
- 下一步和回退方案已写入 `snipaste/README.md` 的「2026-12-07 追加实验」「下一步」两节。

### Snipaste 色板编辑器定位（同日）

- 在二进制里找到免费版環境設定 → インターフェース → 第三子页的色板编辑器：`group_palette`、`colorBoard`、`pb_applyPalette`、`pb_importPalette`、`pb_exportPalette`，提示文字为「Click or drag the color buttons to customize the palette.」。
- 代码路径显示 ColorPicker 会读取 `Interface/palette` 的主行并填充 `ColorBoardWidget`；Paster 的 2×10 快速条是另一个控件。
- 下一步需要一次界面操作：在色板编辑器里把粉色改为 `#FCC1E0` 并 Apply，然后验证文字标注边框。已记入本文件开头的「待用户许可的本机操作」。

### 第1、2项已推送到origin（2026-12-07）

- `git push origin HEAD`：`3f3a502..3f85d17`，`main`与`origin/main`同步。
- 包含第1、2项实现与验证，以及2026-12-07需求记录和Snipaste维护文档。没有向`upstream`推送，没有开PR。
- 第1、2项不重做。常驻layer103已由用户确认，本轮保持。
- 第5至8项的待确认问题按「不等确认」的默认决策执行，见`docs/requirements.md` D9。实现顺序：5→7→8→6。

### Snipaste调色板脚本（仅代码，2026-12-07）

- 旧`palette_tool.py`解码漏读`uniqueCount`（`>iii`只吃3个`qint32`），编码值无法往返。改为`>iiii`并加上`test`自测。
- 新增`set_palette.py`：默认只打印粉色位`#FCC1E0`的编码值。旧稿会直接写`~/.snipaste/config.ini`，这会改本机正在用的Snipaste配置，改为必须显式`--write`。
- 未对本机`~/.snipaste/config.ini`执行写入，未重启Snipaste。色板界面改色、Apply、文字标注验证仍在「待用户许可的本机操作」。

### 第5项：点击效果最小范围（2026-12-07）

- 「点击效果大小」对应`clickScaleBinding()`，同时写入`diskScale`/`ringScale`/`shardScale`，放缩圆盘、弧光、碎片。
- 滑杆下限从`0.4`改为`0.08`（`0.4 × 20%`），上限仍为`1.6`。常量放在`FXSettings.clickScaleMin`/`clickScaleMax`。
- 默认值仍是`0.8`，已有配置不迁移。
- 单元测试覆盖：新下限是旧下限的20%、上限不变、绑定可写成`0.08`。`./test.sh` 465项通过；`./build.sh`通过。
- 未启动GUI。滑到最低时的视觉确认见本文件开头清单第5条。

### 第7项：全局三角粒子大小（2026-12-07）

- 新增设置`triangleScale`，默认`1.0`，面板滑杆`0...4`。
- 只在绘制时乘到碎片尺寸（`ParticleSystem.shardDrawSize`），不改生成时的速度和散开半径，也不改圆盘/弧光。
- `clickScaleBinding()`仍同时写`diskScale`/`ringScale`/`shardScale`，但不写`triangleScale`，两者独立。
- 第6项每个SVG的尺寸百分比将以`triangleScale = 1.0`为100%基准。
- 未启动GUI。视觉确认见本文件开头清单第6条。

### 第8项：尾迹外发光白底不变暗（2026-12-07）

- 原因：不是缺additive pass。halo把深蓝写成非0 alpha后，窗口src-over到白底会压暗。分析见`docs/research.md`第7节。
- 改动：`bloom_add_fragment`返回alpha 0；additive管线alpha为`Zero/One`，不抬窗口alpha。无新pass、无屏幕录制。
- 单元测试覆盖：旧src-over会压暗白色、新alpha 0不会、黑底上仍有光、shader源码含`float4(n * a, 0.0)`。
- 未启动GUI。白底/深色底观感和帧率见本文件开头清单第7条。

### 第6项：SVG主题替换三角粒子（2026-12-07）

- 新设置`themeAssets`。文件复制到`~/Library/Application Support/BA Click/themes/<uuid>.svg`，不进git。
- 抽样：只在`enabled && probability > 0`的项里按权重归一化；全部禁用或没有项时`themeId`为nil，绘制走原三角贴图。
- 尺寸：`triangleScale * (sizePercent / 100)`。SVG保留原色，不乘BA粒子色，不解释SVG内部动画。
- 设置面板：导入走`NSOpenPanel`（sheet，不`activate`应用）。可禁用和移除。测试不打开真实面板，用`ThemeLibrary.importSVGs(from:)`。
- 「恢复默认设置」保留已导入主题，和点击统计一样当作用户库而不是调参。
- 未启动GUI。导入、替换、概率、尺寸、回退三角的视觉确认见本文件开头清单第8条。

### 第3、4项：本轮不接着做（2026-12-07）

- 第5至8项已实现并推送到origin。
- 第4项超高采样率：不实现。可行性已写在`docs/research.md`第4节，不再重做调研。
- 第3项配色修改、第4项拖尾长度：没有余力完整做完，不半做。列为当前待办。

#### 当前待办

1. 第3项：配色修改。单独指定拖尾颜色；三角粒子颜色/颜色集/随机方式；拖尾渐变。
2. 第4项：拖尾长度可调。不要做超高采样率。
