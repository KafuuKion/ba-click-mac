import AppKit
import CoreGraphics

/// Watches for the macOS built-in screenshot tool.
///
/// `NSWindow.sharingType = .none` makes a window's content uncapturable, but
/// the screenshot window picker still hit-tests the window itself: it selects
/// the full-screen overlay, then fails with "Unable to capture window image".
/// The reliable fix is to take the overlays out of the window server while the
/// screenshot UI is on screen, and put them back when it exits.
///
/// Matching only layer >= 1498 plus a bundle-id lookup missed window-picker
/// mode: that UI often lives around layer 25...1000, and
/// `NSRunningApplication.bundleIdentifier` is frequently nil for the agent.
/// Interactive capture windows are now: on-screen, alpha > 0, layer above the
/// lingering layer-24 leftover, owned by screencapture / screencaptureui /
/// Screenshot (name or bundle id).
final class ScreenshotUIMonitor {
    /// Agent that hosts the crosshair / window picker / toolbar.
    static let screencaptureUIBundleID = "com.apple.screencaptureui"
    /// Screenshot.app launcher (⌘⇧5); transient, but include it while present.
    static let screenshotLauncherBundleID = "com.apple.screenshot.launcher"
    /// The command-line `screencapture` process (no NSRunningApplication /
    /// bundle id) owns the full-screen input shield before the UI agent starts.
    static let screencaptureProcessName = "screencapture"
    /// After the UI closes, the agent keeps a layer-24 window for a few
    /// seconds. That leftover must not keep the overlays hidden.
    static let lingeringMaxLayer = 24

    /// Called on the main thread whenever the screenshot UI appears or exits.
    var onChange: ((Bool) -> Void)?

    private(set) var isActive = false
    private var pollTimer: Timer?

    func start() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        refresh()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func refresh() {
        let active = Self.isScreenshotUIActive()
        guard active != isActive else { return }
        isActive = active
        dlog("[screenshot] built-in capture UI \(active ? "appeared" : "exited")")
        onChange?(active)
    }

    private static func isScreenshotUIActive() -> Bool {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else {
            return isScreenshotUIProcessRunning()
        }
        return isScreenshotUIActive(in: list, uiProcessRunning: isScreenshotUIProcessRunning())
    }

    /// Pure predicate (unit-tested).
    static func isScreenshotUIActive(
        in windows: [[String: Any]],
        uiProcessRunning: Bool,
        bundleIDForPID: (pid_t) -> String? = {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        }
    ) -> Bool {
        for window in windows {
            guard let pid = window[kCGWindowOwnerPID as String] as? Int else { continue }
            let owner = window[kCGWindowOwnerName as String] as? String
            let bundleID = bundleIDForPID(pid_t(pid))
            guard isCaptureOwner(name: owner, bundleID: bundleID) else { continue }
            let onscreen = window[kCGWindowIsOnscreen as String] as? Bool ?? true
            let alpha = window[kCGWindowAlpha as String] as? Double ?? 1
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            guard onscreen, alpha > 0, layer > lingeringMaxLayer else { continue }
            if owner == screencaptureProcessName && !isCaptureAgent(bundleID: bundleID) {
                if uiProcessRunning { return true }
                continue
            }
            return true
        }
        return false
    }

    static func isCaptureOwner(name: String?, bundleID: String?) -> Bool {
        if isCaptureAgent(bundleID: bundleID) { return true }
        guard let name, !name.isEmpty else { return false }
        let lower = name.lowercased()
        if lower == screencaptureProcessName { return true }
        if lower == "screencaptureui" || lower == "screenshot" { return true }
        if lower.contains("screencapture") { return true }
        if name.contains("スクリーンショット") { return true }
        return false
    }

    static func isCaptureAgent(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleID == screencaptureUIBundleID || bundleID == screenshotLauncherBundleID
    }

    private static func isScreenshotUIProcessRunning() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: screencaptureUIBundleID).isEmpty {
            return true
        }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: screenshotLauncherBundleID).isEmpty
    }
}
