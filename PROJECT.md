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
- 第3项配色已在`1.3.0`做完，`1.4.0`补了系统颜色选择器和hex输入，`1.5.0`把尾迹/外发光/点击各部分拆开，`1.6.0`补上各部位独立的带概率颜色随机，`1.7.0`给尾迹/外发光/圆盘/弧光加上随机色相，并让尾迹和外发光在采样点之间渐变连接。第4项拖尾长度仍待办。第4项超高采样率不实现，调研见`docs/research.md`第4节。
- 2026-12-07追加第5至8项已实现。验收：第3、4、5项下限和第7项大小、Snipaste区域截图通过；系统窗口截图和白底可见性失败，已在`1.3.0`修；`1.4.0`再把粒子改回原版渲染，并调整尾迹青蓝色。
- 测试：见`docs/progress.md`最近一次记录。当前版本`1.7.0`。
- 用户已确认接受常驻103。强制置顶因此删掉：layer 103已经高于Dock和菜单栏。
- 待再测事项见`docs/progress.md`开头清单。
- Snipaste热键守护和调色板不属于本fork，只留在本机`snipaste/`（gitignore）。已用filter从历史删除`snipaste/`并force push到origin/main。BA Click对Snipaste检测器/layer 103的调研和实现仍保留。
- 第1、2项及后续文档已推送到fork的`origin/main`。不向`upstream`推送，是否发PR另行决定。
- 版本规则（2026-12-07）：一组新功能加`.1`，bug修复和版本内迭代加`.0.1`。当前`1.7.0`。写入点是`build.sh`的`VERSION`与`AppInfo.fallbackVersion`。
- 应用内检查更新和GitHub仓库按钮指向`KafuuKion/ba-click-mac`。
