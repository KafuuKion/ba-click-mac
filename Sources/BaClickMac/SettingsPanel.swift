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

            disabledAppsSection

            Divider()

            slider(L10n.t("trailThickness"), value: store.binding(\.trailScale), range: 0.5...5.0)
            slider(L10n.t("trailGlow"), value: store.binding(\.trailBloomStrength), range: 0...8.0)
            slider(L10n.t("clickSize"), value: store.clickScaleBinding(), range: FXSettings.clickScaleMin...FXSettings.clickScaleMax)
            slider(L10n.t("clickBrightness"), value: store.binding(\.clickBrightness), range: 0...3.0)
            slider(L10n.t("clickDiskOpacity"), value: store.binding(\.clickDiskOpacity), range: 0...1.0)
            slider(L10n.t("triangleScale"), value: store.binding(\.triangleScale), range: FXSettings.triangleScaleMin...FXSettings.triangleScaleMax)
            slider(L10n.t("triangleOpacity"), value: store.binding(\.triangleOpacity), range: 0...1.0, decimals: 2)
            Toggle(L10n.t("shardFlicker"), isOn: store.binding(\.shardFlickerEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("shardFlickerHelp"))
            if store.model.shardFlickerEnabled {
                slider(
                    L10n.t("shardFlickerDuration"),
                    value: store.binding(\.shardFlickerDuration),
                    range: EffectColoring.flickerDurationMin...EffectColoring.flickerDurationMax
                )
                .help(L10n.t("shardFlickerDurationHelp"))
                slider(
                    L10n.t("shardFlickerFrequency"),
                    value: store.binding(\.shardFlickerFrequency),
                    range: EffectColoring.flickerFrequencyMin...EffectColoring.flickerFrequencyMax,
                    decimals: 0
                )
                .help(L10n.t("shardFlickerFrequencyHelp"))
            }

            Divider()

            partColorBlock(
                title: L10n.t("trailColorSection"),
                mode: store.binding(\.trailColorMode),
                startTitle: L10n.t("trailColor"),
                endTitle: L10n.t("trailColorEnd"),
                start: store.hexStringBinding(\.trailColor),
                end: store.hexStringBinding(\.trailColorEnd),
                palette: \.trailPalette,
                defaultHex: store.model.trailColor
            )
            partColorBlock(
                title: L10n.t("glowColorSection"),
                mode: store.binding(\.glowColorMode),
                startTitle: L10n.t("glowColor"),
                endTitle: L10n.t("glowColorEnd"),
                start: store.hexStringBinding(\.glowColor),
                end: store.hexStringBinding(\.glowColorEnd),
                palette: \.glowPalette,
                defaultHex: store.model.glowColor
            )
            Text(L10n.t("glowColorHelp"))
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            Text(L10n.t("clickDiskSection"))
            slider(
                L10n.t("partDuration"),
                value: store.binding(\.diskLifetimeMs),
                range: FXSettings.diskLifetimeMin...FXSettings.diskLifetimeMax,
                decimals: 0
            )
            partColorBlock(
                title: L10n.t("diskColor"),
                mode: store.binding(\.diskColorMode),
                startTitle: L10n.t("diskColor"),
                endTitle: L10n.t("diskColorEnd"),
                start: store.hexStringBinding(\.diskColor),
                end: store.hexStringBinding(\.diskColorEnd),
                palette: \.diskPalette,
                defaultHex: store.model.diskColor
            )

            Text(L10n.t("clickRingSection"))
            slider(
                L10n.t("partDuration"),
                value: store.binding(\.ringLifetimeMs),
                range: FXSettings.ringLifetimeMin...FXSettings.ringLifetimeMax,
                decimals: 0
            )
            partColorBlock(
                title: L10n.t("ringColor"),
                mode: store.binding(\.ringColorMode),
                startTitle: L10n.t("ringColor"),
                endTitle: L10n.t("ringColorEnd"),
                start: store.hexStringBinding(\.ringColor),
                end: store.hexStringBinding(\.ringColorEnd),
                palette: \.ringPalette,
                defaultHex: store.model.ringColor
            )

            Text(L10n.t("particleColorSection"))
            slider(
                L10n.t("partDuration"),
                value: store.binding(\.clickShardLifetimeMs),
                range: FXSettings.clickShardLifetimeMin...FXSettings.clickShardLifetimeMax,
                decimals: 0
            )
            Picker(L10n.t("particleColorMode"), selection: store.binding(\.particleColorMode)) {
                Text(L10n.t("colorModeOriginal")).tag(ParticleColorMode.original.rawValue)
                Text(L10n.t("colorModeSolid")).tag(ParticleColorMode.single.rawValue)
                Text(L10n.t("colorModeGradient")).tag(ParticleColorMode.gradient.rawValue)
                Text(L10n.t("colorModeRandom")).tag(ParticleColorMode.random.rawValue)
                Text(L10n.t("colorModeRandomHue")).tag(ParticleColorMode.randomHue.rawValue)
            }
            .labelsHidden()
            if store.model.particleColorMode == ParticleColorMode.single.rawValue
                || store.model.particleColorMode == ParticleColorMode.gradient.rawValue {
                HexColorRow(title: L10n.t("particleColor"), hex: store.hexStringBinding(\.particleColor))
            }
            if store.model.particleColorMode == ParticleColorMode.gradient.rawValue {
                HexColorRow(title: L10n.t("particleColorEnd"), hex: store.hexStringBinding(\.particleColorEnd))
            }
            if EffectColoring.isRandomMode(store.model.particleColorMode) {
                randomPaletteEditor(palette: \.particlePalette, defaultHex: store.model.particleColor)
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
            slider(L10n.t("themeProbability"), value: store.themeBinding(asset.id, \.probability), range: ThemeAsset.probabilityMin...ThemeAsset.probabilityMax, decimals: 0)
            slider(L10n.t("themeSize"), value: store.themeBinding(asset.id, \.sizePercent), range: ThemeAsset.sizePercentMin...ThemeAsset.sizePercentMax, decimals: 0)
            slider(L10n.t("themeRotation"), value: store.themeBinding(asset.id, \.rotationDegrees), range: ThemeAsset.rotationMin...ThemeAsset.rotationMax, decimals: 0)
        }
    }

    private var disabledAppsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.t("disabledApps"))
                    .help(L10n.t("disabledAppsHelp"))
                Spacer()
                Button(L10n.t("addDisabledApp")) {
                    store.requestPickDisabledApps?()
                }
                .controlSize(.small)
            }
            DisabledAppsDropList(store: store)
        }
    }

    private func slider(
        _ title: String,
        value: Binding<Float>,
        range: ClosedRange<Float>,
        decimals: Int = 2
    ) -> some View {
        SliderWithNumber(title: title, value: value, range: range, decimals: decimals)
    }

    @ViewBuilder
    private func partColorBlock(
        title: String,
        mode: Binding<String>,
        startTitle: String,
        endTitle: String,
        start: Binding<String>,
        end: Binding<String>,
        palette: WritableKeyPath<FXSettings, [WeightedColor]>,
        defaultHex: String
    ) -> some View {
        Text(title)
        Picker(title, selection: mode) {
            Text(L10n.t("colorModeOriginal")).tag(TrailColorMode.original.rawValue)
            Text(L10n.t("colorModeSolid")).tag(TrailColorMode.solid.rawValue)
            Text(L10n.t("colorModeGradient")).tag(TrailColorMode.gradient.rawValue)
            Text(L10n.t("colorModeRandom")).tag(TrailColorMode.random.rawValue)
            Text(L10n.t("colorModeRandomHue")).tag(TrailColorMode.randomHue.rawValue)
        }
        .labelsHidden()
        if mode.wrappedValue == TrailColorMode.solid.rawValue {
            HexColorRow(title: startTitle, hex: start)
        }
        if mode.wrappedValue == TrailColorMode.gradient.rawValue {
            HexColorRow(title: startTitle, hex: start)
            HexColorRow(title: endTitle, hex: end)
        }
        if EffectColoring.isRandomMode(mode.wrappedValue) {
            randomPaletteEditor(palette: palette, defaultHex: defaultHex)
        }
    }

    @ViewBuilder
    private func randomPaletteEditor(
        palette: WritableKeyPath<FXSettings, [WeightedColor]>,
        defaultHex: String
    ) -> some View {
        if store.model[keyPath: palette].isEmpty {
            Text(L10n.t("colorRandomEmpty"))
                .font(.caption)
                .foregroundColor(.secondary)
        } else {
            ForEach(store.model[keyPath: palette]) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        HexColorRow(
                            title: L10n.t("colorEntry"),
                            hex: store.paletteHexBinding(palette, id: entry.id)
                        )
                        Button(L10n.t("removePaletteColor")) {
                            store.removePaletteColor(palette, id: entry.id)
                        }
                        .controlSize(.mini)
                    }
                    slider(
                        L10n.t("themeProbability"),
                        value: store.paletteProbabilityBinding(palette, id: entry.id),
                        range: WeightedColor.probabilityMin...WeightedColor.probabilityMax,
                        decimals: 0
                    )
                }
            }
        }
        Button(L10n.t("addPaletteColor")) {
            store.addPaletteColor(palette, defaultHex: defaultHex)
        }
        .controlSize(.small)
    }
}

private struct DisabledAppsDropList: View {
    @ObservedObject var store: SettingsStore
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if store.model.disabledApps.isEmpty {
                Text(L10n.t("disabledAppsEmpty"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(store.model.disabledApps) { app in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                            .resizable()
                            .frame(width: 16, height: 16)
                        Text(app.displayName)
                            .lineLimit(1)
                        Spacer()
                        Button(L10n.t("removeDisabledApp")) {
                            store.removeDisabledApp(id: app.id)
                        }
                        .controlSize(.mini)
                    }
                }
            }
            Text(L10n.t("disabledAppsDrop"))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: dropTargeted ? 2 : 1)
        )
        .onDrop(of: [.fileURL, .application], isTargeted: $dropTargeted, perform: ingestDrop)
    }

    private func ingestDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        store.addDisabledApps(from: [url])
                    }
                }
                continue
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let url = DisabledAppResolver.url(fromDropItem: item) else { return }
                    DispatchQueue.main.async {
                        store.addDisabledApps(from: [url])
                    }
                }
            }
        }
        return accepted
    }
}

private struct SliderWithNumber: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var decimals: Int = 2
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(title)
                .frame(width: 108, alignment: .leading)
                .lineLimit(1)
            Slider(value: $value, in: range)
                .controlSize(.small)
            TextField("", text: $text)
                .frame(width: 54)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .onSubmit { commit() }
                .onChange(of: focused) { _, on in
                    if !on { commit() }
                }
                .onChange(of: value) { _, v in
                    if !focused { text = format(v) }
                }
                .onAppear { text = format(value) }
        }
    }

    private func format(_ v: Float) -> String {
        String(format: "%.\(decimals)f", v)
    }

    private func commit() {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        if let parsed = Float(raw) {
            value = min(max(parsed, range.lowerBound), range.upperBound)
        }
        text = format(value)
    }
}

/// Accessory apps do not surface SwiftUI `ColorPicker`'s panel. `NSColorWell`
/// plus a brief `.regular` activation policy opens the system color panel.
private struct HexColorRow: View {
    let title: String
    @Binding var hex: String
    @State private var draft = ""
    @FocusState private var hexFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
            Spacer()
            ColorWellView(hex: $hex)
                .frame(width: 44, height: 24)
            TextField(L10n.t("colorHex"), text: $draft)
                .font(.system(.body, design: .monospaced))
                .frame(width: 92)
                .textFieldStyle(.roundedBorder)
                .focused($hexFocused)
                .onSubmit { commitHex() }
                .onChange(of: hexFocused) { _, on in
                    if !on { commitHex() }
                }
                .onChange(of: hex) { _, v in
                    if !hexFocused { draft = ColorHex.normalize(v) ?? v }
                }
                .onAppear { draft = ColorHex.normalize(hex) ?? hex }
        }
    }

    private func commitHex() {
        if let normalized = ColorHex.normalize(draft) {
            hex = normalized
            draft = normalized
        } else {
            draft = ColorHex.normalize(hex) ?? hex
        }
    }
}

private struct ColorWellView: NSViewRepresentable {
    @Binding var hex: String

    func makeCoordinator() -> Coordinator {
        Coordinator(hex: $hex)
    }

    func makeNSView(context: Context) -> ActivatingColorWell {
        let well = ActivatingColorWell()
        well.isBordered = true
        well.color = ColorHex.nsColor(hex)
        well.target = context.coordinator
        well.action = #selector(Coordinator.changed(_:))
        return well
    }

    func updateNSView(_ nsView: ActivatingColorWell, context: Context) {
        context.coordinator.hex = $hex
        guard !nsView.isActive else { return }
        let next = ColorHex.nsColor(hex)
        if ColorHex.string(fromNS: nsView.color) != ColorHex.string(fromNS: next) {
            nsView.color = next
        }
    }

    final class Coordinator: NSObject {
        var hex: Binding<String>
        init(hex: Binding<String>) { self.hex = hex }

        @objc func changed(_ sender: NSColorWell) {
            hex.wrappedValue = ColorHex.string(fromNS: sender.color)
        }
    }
}

private final class ActivatingColorWell: NSColorWell {
    private var didPromotePolicy = false

    override func activate(_ exclusive: Bool) {
        if NSApp.activationPolicy() == .accessory {
            NSApp.setActivationPolicy(.regular)
            didPromotePolicy = true
        }
        NSApp.activate(ignoringOtherApps: true)
        super.activate(exclusive)
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.orderFront(nil)
    }

    override func deactivate() {
        super.deactivate()
        restoreAccessoryPolicy()
    }

    private func restoreAccessoryPolicy() {
        guard didPromotePolicy else { return }
        didPromotePolicy = false
        NSApp.setActivationPolicy(.accessory)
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
        store.requestPickDisabledApps = { [weak self] in
            self?.pickDisabledApps()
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
    private func pickDisabledApps() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.allowsMultipleSelection = true
        open.allowedContentTypes = [.application]
        open.treatsFilePackagesAsDirectories = false
        open.message = L10n.t("addDisabledApp")
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK else { return }
            self?.store.addDisabledApps(from: open.urls)
        }
        if let panel {
            open.beginSheetModal(for: panel, completionHandler: handler)
        } else {
            open.begin(completionHandler: handler)
        }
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
