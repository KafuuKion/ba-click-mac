import AppKit

/// Watches for the macOS built-in screenshot tool.
///
/// `NSWindow.sharingType = .none` makes a window's content uncapturable, but
/// the screenshot window picker still hit-tests the window itself: it selects
/// the full-screen overlay, then fails with "Unable to capture window image".
/// The reliable fix is to take the overlays out of the window server while the
/// screenshot UI is on screen, and put them back when it exits.
///
/// The UI runs as the `com.apple.screencaptureui` agent. NSWorkspace launch /
/// terminate notifications are not delivered for it on macOS 26 (verified
/// locally), so a cheap 5 Hz poll of the running-app list is the primary
/// signal. The poll only queries LaunchServices; it does not touch the GPU.
final class ScreenshotUIMonitor {
    /// Agent that hosts the crosshair / window picker / toolbar.
    static let screencaptureUIBundleID = "com.apple.screencaptureui"
    /// Screenshot.app launcher (⌘⇧5); transient, but include it while present.
    static let screenshotLauncherBundleID = "com.apple.screenshot.launcher"

    /// Called on the main thread whenever the screenshot UI appears or exits.
    var onChange: ((Bool) -> Void)?

    private(set) var isActive = false
    private var pollTimer: Timer?

    func start() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        refresh()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func refresh() {
        let active = Self.isScreenshotUIRunning()
        guard active != isActive else { return }
        isActive = active
        dlog("[screenshot] built-in capture UI \(active ? "appeared" : "exited")")
        onChange?(active)
    }

    private static func isScreenshotUIRunning() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: screencaptureUIBundleID).isEmpty {
            return true
        }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: screenshotLauncherBundleID).isEmpty
    }
}
