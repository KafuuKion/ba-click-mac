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
/// The UI process (`com.apple.screencaptureui`) is NOT a good activity signal.
/// After its toolbar / picker disappears it stays alive for several seconds
/// with an on-screen layer-24 window. Polling its lifetime therefore kept the
/// overlays hidden long after the UI was gone, and clicks made in the meantime
/// queued up. What matters is the high-level input shield / toolbar at layer
/// 1498/1499. Those windows leave the screen immediately when the UI closes,
/// so a cheap 20 Hz window-list poll restores the overlays right away.
final class ScreenshotUIMonitor {
    /// Agent that hosts the crosshair / window picker / toolbar.
    static let screencaptureUIBundleID = "com.apple.screencaptureui"
    /// Screenshot.app launcher (⌘⇧5); transient, but include it while present.
    static let screenshotLauncherBundleID = "com.apple.screenshot.launcher"
    /// The command-line `screencapture` process (no NSRunningApplication /
    /// bundle id) owns the full-screen input shield before the UI agent starts.
    static let screencaptureProcessName = "screencapture"
    /// Capture UI input shield / toolbar layer. The `screencapture` CLI also
    /// owns a short-lived shield before the agent launches, but that process
    /// can outlive a crashed agent; the CLI shield only counts while the UI
    /// agent process is running. The lingering layer-24 window kept alive
    /// after the UI closes is below this threshold and must not count.
    static let uiWindowMinLayer = 1498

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
            // The window server should always answer; fall back to process
            // lifetime only if it does not.
            return isScreenshotUIProcessRunning()
        }
        return isScreenshotUIActive(in: list, uiProcessRunning: isScreenshotUIProcessRunning())
    }

    /// Pure predicate (unit-tested). A window counts as the capture UI when it
    /// is on screen, visible, at or above the input-shield layer, and either
    /// belongs to the UI agent, or is the `screencapture` CLI shield while the
    /// UI agent is running.
    ///
    /// The CLI shield appears before the agent's own toolbar, so hiding on the
    /// agent window alone would let the window picker hit-test the overlay
    /// during that gap. Requiring the agent process stops a stale shield
    /// (left behind by a crashed / killed UI) from hiding the overlays forever.
    static func isScreenshotUIActive(
        in windows: [[String: Any]],
        uiProcessRunning: Bool,
        bundleIDForPID: (pid_t) -> String? = {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        }
    ) -> Bool {
        for window in windows {
            guard let pid = window[kCGWindowOwnerPID as String] as? Int,
                  let layer = window[kCGWindowLayer as String] as? Int,
                  layer >= uiWindowMinLayer else { continue }
            let onscreen = window[kCGWindowIsOnscreen as String] as? Bool ?? true
            guard onscreen else { continue }
            let alpha = window[kCGWindowAlpha as String] as? Double ?? 1
            guard alpha > 0 else { continue }
            if window[kCGWindowOwnerName as String] as? String == screencaptureProcessName {
                if uiProcessRunning { return true }
                continue
            }
            guard let bundleID = bundleIDForPID(pid_t(pid)) else { continue }
            if bundleID == screencaptureUIBundleID || bundleID == screenshotLauncherBundleID {
                return true
            }
        }
        return false
    }

    private static func isScreenshotUIProcessRunning() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: screencaptureUIBundleID).isEmpty {
            return true
        }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: screenshotLauncherBundleID).isEmpty
    }
}
