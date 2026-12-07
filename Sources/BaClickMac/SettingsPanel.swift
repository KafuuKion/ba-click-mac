import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Management panel (Apple native controls) opened from the menu bar icon.
struct SettingsPanelView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var updates: UpdateManager
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t("language"))
                Spacer()
                Picker(L10n.t("language"), selection: store.binding(\.language)) {
                    Text("自动 / Auto").tag("auto")
                    Text("中文").tag("zh")
                    Text("English").tag("en")
                    Text("日本語").tag("ja")
                }
                .labelsHidden()
                .frame(width: 120)
            }

            Toggle(L10n.t("enableEffects"), isOn: store.binding(\.enabled))
                .toggleStyle(.switch)
                .controlSize(.small)
            Toggle(L10n.t("powerConnectedOnly"), isOn: store.binding(\.powerConnectedOnly))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("powerConnectedOnlyHelp"))
            Toggle(L10n.t("forceTopmost"), isOn: store.binding(\.forceTopmost))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("forceTopmostHelp"))
            Toggle(L10n.t("launchAtLogin"), isOn: $store.launchAtLogin)
                .toggleStyle(.switch)
                .controlSize(.small)
            Toggle(L10n.t("trailAlwaysVisible"), isOn: store.binding(\.trailAlwaysVisible))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("trailHelp"))
            Toggle(L10n.t("rightClickEffect"), isOn: store.binding(\.rightClickEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)
            Toggle(L10n.t("middleClickEffect"), isOn: store.binding(\.middleClickEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)

            Divider()

            slider(L10n.t("trailThickness"), value: store.binding(\.trailScale), range: 0.5...5.0)
            slider(L10n.t("trailGlow"), value: store.binding(\.trailBloomStrength), range: 0...8.0)
            slider(L10n.t("clickSize"), value: store.clickScaleBinding(), range: FXSettings.clickScaleMin...FXSettings.clickScaleMax)
            slider(L10n.t("clickBrightness"), value: store.binding(\.clickBrightness), range: 0...3.0)
            slider(L10n.t("clickDiskOpacity"), value: store.binding(\.clickDiskOpacity), range: 0...1.0)
            slider(L10n.t("triangleScale"), value: store.binding(\.triangleScale), range: FXSettings.triangleScaleMin...FXSettings.triangleScaleMax)
            slider(L10n.t("triangleOpacity"), value: store.binding(\.triangleOpacity), range: 0...1.0)
            Toggle(L10n.t("shardFlicker"), isOn: store.binding(\.shardFlickerEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("shardFlickerHelp"))

            Divider()

            Text(L10n.t("trailColorSection"))
            Picker(L10n.t("trailColorMode"), selection: store.binding(\.trailColorMode)) {
                Text(L10n.t("colorModeOriginal")).tag(TrailColorMode.original.rawValue)
                Text(L10n.t("colorModeSolid")).tag(TrailColorMode.solid.rawValue)
                Text(L10n.t("colorModeGradient")).tag(TrailColorMode.gradient.rawValue)
            }
            .labelsHidden()
            if store.model.trailColorMode != TrailColorMode.original.rawValue {
                ColorPicker(L10n.t("trailColor"), selection: store.hexColorBinding(\.trailColor), supportsOpacity: false)
            }
            if store.model.trailColorMode == TrailColorMode.gradient.rawValue {
                ColorPicker(L10n.t("trailColorEnd"), selection: store.hexColorBinding(\.trailColorEnd), supportsOpacity: false)
            }

            Text(L10n.t("particleColorSection"))
            Picker(L10n.t("particleColorMode"), selection: store.binding(\.particleColorMode)) {
                Text(L10n.t("colorModeOriginal")).tag(ParticleColorMode.original.rawValue)
                Text(L10n.t("colorModeSolid")).tag(ParticleColorMode.single.rawValue)
                Text(L10n.t("colorModePalette")).tag(ParticleColorMode.palette.rawValue)
                Text(L10n.t("colorModeRandomHue")).tag(ParticleColorMode.randomHue.rawValue)
            }
            .labelsHidden()
            if store.model.particleColorMode == ParticleColorMode.single.rawValue {
                ColorPicker(L10n.t("particleColor"), selection: store.hexColorBinding(\.particleColor), supportsOpacity: false)
            }
            if store.model.particleColorMode == ParticleColorMode.palette.rawValue {
                ForEach(Array(store.model.particlePalette.enumerated()), id: \.offset) { item in
                    HStack {
                        ColorPicker(L10n.t("particleColor"), selection: store.paletteColorBinding(item.offset), supportsOpacity: false)
                        Button(L10n.t("removePaletteColor")) {
                            store.removePaletteColor(at: item.offset)
                        }
                        .controlSize(.mini)
                    }
                }
                Button(L10n.t("addPaletteColor")) {
                    store.addPaletteColor()
                }
                .controlSize(.small)
            }

            Divider()

            HStack {
                Text(L10n.t("themeSection"))
                Spacer()
                Button(L10n.t("importSVG")) {
                    store.requestImportThemes?()
                }
                .controlSize(.small)
            }
            if store.model.themeAssets.isEmpty {
                Text(L10n.t("themeEmpty"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.model.themeAssets) { asset in
                        themeRow(asset)
                    }
                }
            }

            Divider()

            HStack {
                Text(L10n.t("refreshRate"))
                Spacer()
                Picker(L10n.t("refreshRate"), selection: store.binding(\.refreshRate)) {
                    Text("30").tag(30)
                    Text("60").tag(60)
                    Text("120").tag(120)
                    Text("240").tag(240)
                }
                .labelsHidden()
                .frame(width: 90)
            }

            Divider()

            Toggle(L10n.t("clickCountEnabled"), isOn: store.binding(\.clickCountEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)
            Text(String(format: L10n.t("clickCountLabel"), store.model.clickCount))
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            Toggle(L10n.t("autoUpdateCheck"), isOn: store.binding(\.autoUpdateCheck))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("autoUpdateCheckHelp"))

            // Update check + GitHub repo on one row, each expanding to fill
            // the full width. On macOS the button bezel only stretches when the
            // LABEL (not the button) expands, so maxWidth goes on the Text.
            HStack(spacing: 8) {
                Button(action: { updates.checkForUpdates() }) {
                    Text(L10n.t("checkForUpdates")).frame(maxWidth: .infinity)
                }
                .disabled(updateBusy)
                Button(action: { updates.openRepository() }) {
                    Text(L10n.t("openGitHub")).frame(maxWidth: .infinity)
                }
            }
            HStack {
                statusText
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if updates.state == .updateAvailable {
                    Button(L10n.t("updateNow")) { updates.installUpdate() }
                        .controlSize(.small)
                }
            }
            .frame(height: 22)

            Divider()

            HStack {
                Button(L10n.t("resetToDefaults")) { confirmReset = true }
                    .controlSize(.small)
                Spacer()
                Button(L10n.t("quit")) { NSApp.terminate(nil) }
            }
            .confirmationDialog(
                L10n.t("resetConfirm"),
                isPresented: $confirmReset,
                titleVisibility: .visible
            ) {
                Button(L10n.t("resetToDefaults"), role: .destructive) {
                    store.resetToDefaults()
                }
                Button(L10n.t("cancel"), role: .cancel) {}
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .padding(.top, 30) // clear the native traffic lights (fullSizeContentView)
        .frame(width: 380)
        }
        .frame(maxHeight: 640)
    }

    private var updateBusy: Bool {
        switch updates.state {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    @ViewBuilder
    private var statusText: some View {
        switch updates.state {
        case .idle:
            // Always show the running version when there's nothing to report.
            Text("v\(AppInfo.version)")
        case .checking:
            Text(L10n.t("checkingUpdates"))
        case .upToDate:
            Text(L10n.upToDateLabel(currentVersion: AppInfo.version))
        case .updateAvailable:
            Text("\(L10n.t("updateAvailable")) v\(updates.latestVersion ?? "")")
        case .downloading:
            Text("\(L10n.t("downloadingUpdate")) \(Int(updates.downloadProgress * 100))%")
        case .installing:
            Text(L10n.t("installingUpdate"))
        case .failed(let message):
            Text(message)
        }
    }

    private func themeRow(_ asset: ThemeAsset) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("", isOn: store.themeBinding(asset.id, \.enabled))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                Text(asset.displayName)
                    .lineLimit(1)
                Spacer()
                Button(L10n.t("removeTheme")) {
                    store.removeThemeAsset(id: asset.id)
                }
                .controlSize(.mini)
            }
            slider(L10n.t("themeProbability"), value: store.themeBinding(asset.id, \.probability), range: ThemeAsset.probabilityMin...ThemeAsset.probabilityMax)
            slider(L10n.t("themeSize"), value: store.themeBinding(asset.id, \.sizePercent), range: ThemeAsset.sizePercentMin...ThemeAsset.sizePercentMax)
            slider(L10n.t("themeRotation"), value: store.themeBinding(asset.id, \.rotationDegrees), range: ThemeAsset.rotationMin...ThemeAsset.rotationMax)
        }
    }

    private func slider(_ title: String, value: Binding<Float>, range: ClosedRange<Float>) -> some View {
        HStack {
            Text(title)
                .frame(width: 150, alignment: .leading)
                .lineLimit(1)
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }
}

/// Hosts the SwiftUI panel in a titled NSPanel with a frosted-glass body.
/// `titlebarAppearsTransparent` + `fullSizeContentView` keep the native
/// traffic lights (red/yellow/green) and title-bar dragging while the window
/// itself stays transparent so the glass blur shows through. The panel is
/// non-activating, so the app never becomes frontmost and the global mouse
/// monitor keeps feeding the overlay while the panel is used.
final class SettingsPanelController: NSObject {
    /// Panel window level: below the effect overlay (which uses a higher
    /// custom level) so effects render on top, but above normal app windows
    /// (level 0). normal = 0, panel = 2.
    private static let panelWindowLevel = NSWindow.Level(rawValue: 2)
    private static let minPanelWidth: CGFloat = 380

    private let store: SettingsStore
    private let updates: UpdateManager
    private var panel: NSPanel?
    private let cornerRadius: CGFloat = 14

    init(store: SettingsStore, updateManager: UpdateManager) {
        self.store = store
        self.updates = updateManager
        super.init()
        store.requestImportThemes = { [weak self] in
            self?.importThemeFiles()
        }

        let hosting = NSHostingView(rootView: SettingsPanelView(store: store, updates: updateManager))
        let contentFitting = hosting.fittingSize
        let size = NSSize(
            width: max(Self.minPanelWidth, contentFitting.width),
            height: contentFitting.height + 10
        )
        let contentRect = NSRect(x: 0, y: 0, width: size.width, height: size.height)

        let panel = NSPanel(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = L10n.t("panelTitle")
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.level = Self.panelWindowLevel
        panel.collectionBehavior = [.moveToActiveSpace]
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)

        // Native Liquid Glass body (NSGlassEffectView, macOS 26+), falling back
        // to classic vibrancy on older systems.
        hosting.frame = contentRect
        hosting.autoresizingMask = [.width, .height]

        let root: NSView
        if let glass = Self.makeGlassEffectView(frame: contentRect, cornerRadius: cornerRadius, content: hosting) {
            root = glass
        } else {
            // Fallback: rounded NSVisualEffectView (.menu material) + content.
            let container = NSView(frame: contentRect)
            container.wantsLayer = true
            container.layer?.cornerRadius = cornerRadius
            container.layer?.masksToBounds = true
            let visual = NSVisualEffectView(frame: container.bounds)
            visual.material = .menu
            visual.blendingMode = .behindWindow
            visual.state = .active
            visual.isEmphasized = true
            visual.autoresizingMask = [.width, .height]
            container.addSubview(visual)
            hosting.frame = container.bounds
            container.addSubview(hosting)
            root = container
        }

        panel.contentView = root
        self.panel = panel
    }

    /// Creates the native `NSGlassEffectView` via runtime lookup so this builds
    /// against SDKs that don't declare it (e.g. CommandLineTools) yet. Returns
    /// nil on macOS < 26 or if the class is missing — callers fall back.
    private static func makeGlassEffectView(
        frame: NSRect,
        cornerRadius: CGFloat,
        content: NSView
    ) -> NSView? {
        guard #available(macOS 26.0, *),
              let cls = NSClassFromString("NSGlassEffectView") as? NSView.Type else {
            return nil
        }
        let glass = cls.init(frame: frame)
        glass.autoresizingMask = [.width, .height]
        if glass.responds(to: Selector(("setCornerRadius:"))) {
            glass.setValue(NSNumber(value: Double(cornerRadius)), forKey: "cornerRadius")
        }
        if glass.responds(to: Selector(("setContentView:"))) {
            glass.setValue(content, forKey: "contentView")
        }
        // NOTE: do NOT enable effectIsInteractive (interactive glass) here — it
        // re-renders continuously based on interaction/content changes, and
        // with the fullscreen effect overlay animating above the panel it
        // caused visible stutter. Static glass is smooth.
        return glass
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func show() {
        guard let panel else { return }
        // Place just below the menu bar, near the top-right (where the status
        // item lives), on the current screen.
        let screen = panel.screen ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameTopLeftPoint(NSPoint(
                x: frame.maxX - size.width - 8,
                y: frame.maxY + 4
            ))
        }
        if panel.isMiniaturized {
            panel.deminiaturize(nil)
        }
        // orderFrontRegardless (instead of makeKeyAndOrderFront) also brings
        // the panel forward when the app is in the background, e.g. when a
        // second launch asks it to show the panel. The panel is non-activating,
        // so this does not steal focus from the app the user is working in.
        panel.orderFrontRegardless()
        panel.makeKey()
        // Auto update check on open (throttled + silent inside UpdateManager).
        if store.model.autoUpdateCheck {
            updates.autoCheckIfDue()
        }
    }

    func close() {
        panel?.orderOut(nil)
    }

    /// File picker only. Does not call `NSApp.activate`, so global mouse
    /// monitoring keeps running. The settings panel may become key.
    private func importThemeFiles() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.allowsMultipleSelection = true
        if let svg = UTType(filenameExtension: "svg") {
            open.allowedContentTypes = [svg]
        }
        open.message = L10n.t("importSVG")
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK else { return }
            self?.store.addThemeAssets(from: open.urls)
        }
        if let panel {
            open.beginSheetModal(for: panel, completionHandler: handler)
        } else {
            open.begin(completionHandler: handler)
        }
    }
}
