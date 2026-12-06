# 项目地图

## 这是什么

`ba-click-mac` 的 fork，目标是添加两个功能：

1. 应用已运行时，重复启动会呼出设置面板。
2. 避免 macOS 自带截图工具的窗口选择器把本应用的全屏叠层当成可截图窗口。

另外记录了本轮不实现的配色、拖尾长度、超高采样率需求。

## 先读哪些文件

| 文件 | 内容 |
|---|---|
| `docs/requirements.md` | 用户原始需求（逐字）、理解口径、实现决策、待确认问题 |
| `docs/progress.md` | 按时间顺序的进展、当前状态、事故记录 |
| `docs/research.md` | 截图窗口选择器调研、来源链接、本机实验数据 |
| `README.md` | 上游项目说明（功能、构建方式） |
| `Sources/BaClickMac/main.swift` | 应用入口、单实例检查 |
| `Sources/BaClickMac/SingleInstance.swift` | `flock` 单实例实现 |
| `Sources/BaClickMac/AppDelegate.swift` | 叠层窗口、渲染循环、菜单栏、设置面板接线 |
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
- 第2项已实现：叠层设置 `sharingType = .none`，并在系统截图 UI 运行时临时隐藏；隐藏/恢复机制已验证，系统窗口截图待用户实际按键确认。
- 第3、4项未实现，本轮不做；第4项已完成可行性调研，见 `docs/research.md` 第4节。
- 待用户手动验证：
  1. `⌘⇧4` 后按空格，点选普通应用窗口，确认能正常保存。
  2. Snipaste 区域截图和窗口识别是否正常。
- 用户确认后再提交、推送 fork，并决定是否向上游发 PR。
