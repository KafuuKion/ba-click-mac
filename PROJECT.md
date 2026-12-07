# 项目地图

## 这是什么

`ba-click-mac` 的 fork，目标是添加两个功能：

1. 应用已运行时，重复启动会呼出设置面板。
2. 避免 macOS 自带截图工具的窗口选择器把本应用的全屏叠层当成可截图窗口。

另外记录了本轮不实现的配色、拖尾长度、超高采样率需求，以及2026-12-07追加的点击最小范围、SVG主题、全局粒子大小、外发光混合模式需求。

## 先读哪些文件

| 文件 | 内容 |
|---|---|
| `docs/requirements.md` | 用户原始需求（逐字）、理解口径、实现决策、待确认问题 |
| `docs/progress.md` | 按时间顺序的进展、当前状态、事故记录 |
| `docs/research.md` | 截图窗口选择器与Snipaste窗口识别调研、来源链接、本机实验数据 |
| `README.md` | 上游项目说明（功能、构建方式） |
| `Sources/BaClickMac/main.swift` | 应用入口、单实例检查 |
| `Sources/BaClickMac/SingleInstance.swift` | `flock` 单实例实现 |
| `Sources/BaClickMac/InstanceActivation.swift` | 第二个实例通知已运行实例打开设置面板 |
| `Sources/BaClickMac/ScreenshotMode.swift` | 系统截图 UI 的窗口检测与隐藏/恢复 |
| `Sources/BaClickMac/AppDelegate.swift` | 叠层窗口、渲染循环、菜单栏、输入闸门、设置面板接线 |
| `Sources/BaClickMac/SettingsPanel.swift` | 设置面板 UI 与显示逻辑 |
| `Sources/BaClickMac/MouseMonitor.swift` | 全局鼠标事件监听 |

## 构建与测试

```bash
./build.sh            # 命令行二进制 .build/ba-click-mac
./build-app.sh        # 可双击的 build/BaClickMac.app
./test.sh             # 单元测试
./run.sh              # 构建（如需要）并运行命令行二进制
```

## 当前状态

- 仓库已 fork、clone、平铺到项目根目录。
- 第1项已实现并验证：重复启动会打开已有设置面板，不会产生第二个实例。
- 第2项已实现：
  - 叠层设置 `sharingType = .none`，区域截图和录屏不包含特效。
  - 系统截图 UI 打开时叠层临时移出窗口栈；改为检测屏幕上的 layer-1499 UI 窗口，shield 消失后约 60 ms 恢复。
  - 隐藏期间不接收点击，恢复后不会集中回放。
  - Snipaste 窗口识别：叠层常驻 layer 103，Snipaste 的检测器会跳过 layer >= 103 的窗口。已验证它能选中下方的 OpenCode 窗口。
- 已知取舍：layer 103 高于菜单栏和 Dock，特效会显示在它们之上。临时升层经实测不可行，因为 Snipaste 会缓存 Snipper 打开时的窗口列表。用户已确认接受常驻103。
- 第3项（配色）和第4项拖尾长度仍未做，列为当前待办，见`docs/progress.md`。第4项超高采样率不实现，调研见`docs/research.md`第4节。
- 2026-12-07追加第5至8项：默认决策见`docs/requirements.md` D9。第5、6、7、8项均已实现，视觉确认见`docs/progress.md`待本机操作清单。
- 测试：`./test.sh` 556项通过，0失败；`./build.sh`通过。`./build-app.sh`本轮未再跑（不启动GUI）。
- 用户已确认接受常驻103。
- 待用户许可后集中做的本机操作见`docs/progress.md`开头清单，包括系统窗口截图、Snipaste区域截图、第5至8项视觉确认。
- Snipaste热键守护和调色板不属于本fork，只留在本机`snipaste/`（gitignore）。已用filter从历史删除`snipaste/`并force push到origin/main。BA Click对Snipaste检测器/layer 103的调研和实现仍保留。
- 第1、2项及后续文档已推送到fork的`origin/main`。不向`upstream`推送，是否发PR另行决定。
- 版本规则（2026-12-07）：一组新功能加`.1`，bug修复和版本内迭代加`.0.1`。已回溯为`1.1.0`（第1、2项）、`1.1.1`（截图修复迭代）、当前`1.2.0`（第5至8项）。写入点是`build.sh`的`VERSION`与`AppInfo.fallbackVersion`。
