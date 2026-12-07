import AppKit
import CoreGraphics
import Darwin
import QuartzCore

/// Watches for the macOS built-in screenshot tool.
///
/// `NSWindow.sharingType = .none` makes a window's content uncapturable, but
/// the screenshot window picker still hit-tests the window itself: it selects
/// the full-screen overlay, then fails with "Unable to capture window image".
/// The reliable fix is to take the overlays out of the window server while the
/// screenshot UI is on screen, and put them back when it exits.
///
/// Window-list polling alone is too late. The CLI `screencapture` process
/// (and a short grace after `screencaptureui` starts) appears 60–100 ms
/// before the picker overlay; hiding on that signal is what lets the
/// picker see the app underneath. Interactive capture windows (layer above
/// the lingering layer-24 leftover) keep the overlays hidden. The leftover
/// layer-24 window after the UI closes must not.
final class ScreenshotUIMonitor {
    /// Agent that hosts the crosshair / window picker / toolbar.
    static let screencaptureUIBundleID = "com.apple.screencaptureui"
    /// Screenshot.app launcher (⌘⇧5); transient, but include it while present.
    static let screenshotLauncherBundleID = "com.apple.screenshot.launcher"
    /// The command-line `screencapture` process (no NSRunningApplication /
    /// bundle id) owns the full-screen input shield before the UI agent starts.
    static let screencaptureProcessName = "screencapture"
    static let screencaptureUIProcessName = "screencaptureui"
    /// After the UI closes, the agent keeps a layer-24 window for a few
    /// seconds. That leftover must not keep the overlays hidden.
    static let lingeringMaxLayer = 24
    /// `screencaptureui` can start before it has a capture window. Keep the
    /// overlays hidden for this long after first seeing the agent so the
    /// picker never snapshots them; leftover layer-24 after the session
    /// must not extend this.
    static let uiStartupGraceSec: TimeInterval = 0.6
    /// ⌘⇧3/4/5/6 is seen slightly before the CLI process. Arm hide this long.
    static let hotkeyGraceSec: TimeInterval = 1.0

    /// Called on the main thread whenever the screenshot UI appears or exits.
    var onChange: ((Bool) -> Void)?

    private(set) var isActive = false
    private var pollTimer: Timer?
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var uiSeenAt: TimeInterval?
    private var hotkeyArmedUntil: TimeInterval = 0

    func start() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer

        // Best-effort: system-reserved capture keys are often swallowed
        // before app monitors, but when they do arrive this hides a frame
        // earlier than process scan. No extra TCC; skip if the monitor is
        // refused.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, Self.isScreenshotHotkey(event) else { return }
            self.hotkeyArmedUntil = CACurrentMediaTime() + Self.hotkeyGraceSec
            self.refresh()
        }
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self else { return }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains(.command) && flags.contains(.shift) {
                self.refresh()
            }
        }
        refresh()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
    }

    private func refresh() {
        let now = CACurrentMediaTime()
        let uiRunning = Self.isScreenshotUIProcessRunning()
        if uiRunning {
            if uiSeenAt == nil { uiSeenAt = now }
        } else {
            uiSeenAt = nil
        }
        let recentlyStarted = uiSeenAt.map { now - $0 < Self.uiStartupGraceSec } ?? false
        let hotkeyArmed = now < hotkeyArmedUntil
        let cliRunning = Self.isScreencaptureCLIRunning()

        let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] ?? []
        let active = Self.isScreenshotUIActive(
            in: list,
            uiProcessRunning: uiRunning,
            cliProcessRunning: cliRunning,
            uiProcessRecentlyStarted: recentlyStarted,
            hotkeyArmed: hotkeyArmed
        )
        guard active != isActive else { return }
        isActive = active
        dlog("[screenshot] built-in capture UI \(active ? "appeared" : "exited")")
        onChange?(active)
    }

    /// Pure predicate (unit-tested).
    static func isScreenshotUIActive(
        in windows: [[String: Any]],
        uiProcessRunning: Bool,
        cliProcessRunning: Bool = false,
        uiProcessRecentlyStarted: Bool = false,
        hotkeyArmed: Bool = false,
        bundleIDForPID: (pid_t) -> String? = {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        }
    ) -> Bool {
        if cliProcessRunning || uiProcessRecentlyStarted || hotkeyArmed {
            return true
        }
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
                // Stuck CLI shield after a crashed agent: ignore unless the
                // UI agent (or the CLI process, handled above) is alive.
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
        if isCaptureProcessName(name) { return true }
        let lower = name.lowercased()
        if lower.contains("screencapture") { return true }
        if lower.contains("screenshot") { return true }
        if name.contains("スクリーンショット") { return true }
        if name.contains("屏幕快照") || name.contains("截屏") || name.contains("截圖") {
            return true
        }
        return false
    }

    static func isCaptureProcessName(_ name: String) -> Bool {
        name == screencaptureProcessName || name == screencaptureUIProcessName
    }

    static func isCaptureAgent(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleID == screencaptureUIBundleID || bundleID == screenshotLauncherBundleID
    }

    /// ⌘⇧3/4/5/6 and the Control (clipboard) variants.
    static func isScreenshotHotkey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let capture: NSEvent.ModifierFlags = [.command, .shift]
        let clipboard = capture.union(.control)
        guard flags == capture || flags == clipboard else { return false }
        guard let chars = event.charactersIgnoringModifiers else { return false }
        return chars == "3" || chars == "4" || chars == "5" || chars == "6"
    }

    private static func isScreenshotUIProcessRunning() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: screencaptureUIBundleID).isEmpty {
            return true
        }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: screenshotLauncherBundleID).isEmpty
    }

    /// The CLI tool is not an `NSRunningApplication`. Scan process names.
    static func isScreencaptureCLIRunning(names: [String]? = nil) -> Bool {
        (names ?? runningProcessNames()).contains { $0 == screencaptureProcessName }
    }

    static func runningProcessNames() -> [String] {
        let rawSize = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard rawSize > 0 else { return [] }
        let count = Int(rawSize) / MemoryLayout<pid_t>.stride
        var pids = [pid_t](repeating: 0, count: count)
        let used = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, rawSize)
        guard used > 0 else { return [] }
        let filled = Int(used) / MemoryLayout<pid_t>.stride
        var names: [String] = []
        var buf = [CChar](repeating: 0, count: 64)
        for pid in pids.prefix(filled) where pid > 0 {
            buf.withUnsafeMutableBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                let n = proc_name(pid, base, UInt32(ptr.count))
                if n > 0 {
                    names.append(String(cString: base))
                }
            }
        }
        return names
    }
}
