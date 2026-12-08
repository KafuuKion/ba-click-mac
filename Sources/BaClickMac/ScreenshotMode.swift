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

    /// Idle poll interval (20 Hz): `sysctl` scan costs < 0.3% CPU and catches
    /// capture starts within ~50 ms; hotkeys/UI bump to 50 Hz immediately.
    static let idlePollInterval: TimeInterval = 0.05
    static let activePollInterval: TimeInterval = 0.02
    /// Matches `Screenshot.app` executable (`kinfo_proc.kp_proc.p_comm`).
    static let screenshotLauncherProcessName = "Screenshot"

    /// Called on the main thread whenever the screenshot UI appears or exits.
    var onChange: ((Bool) -> Void)?

    private(set) var isActive = false
    private var pollTimer: Timer?
    private var currentPollInterval: TimeInterval = 0
    private var fastPollUntil: TimeInterval = 0
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var uiSeenAt: TimeInterval?
    private var hotkeyArmedUntil: TimeInterval = 0
    private let ownPID = Int(getpid())
    private var pidBundleCache: [pid_t: String?] = [:]

    // Reusable buffer for `sysctl(KERN_PROC_ALL)` so 20 Hz polling does zero
    // heap allocations while idle.
    private var procBufferSize: Int = 1024 * 1024
    private var procBuffer: UnsafeMutableRawPointer? = UnsafeMutableRawPointer.allocate(
        byteCount: 1024 * 1024,
        alignment: MemoryLayout<kinfo_proc>.alignment
    )

    deinit {
        stop()
        procBuffer?.deallocate()
        procBuffer = nil
    }

    private func scheduleTimer(interval: TimeInterval, tolerance: TimeInterval) {
        guard interval != currentPollInterval else { return }
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        currentPollInterval = interval
    }

    func start() {
        guard pollTimer == nil else { return }
        scheduleTimer(interval: Self.idlePollInterval, tolerance: 0.015)

        // Best-effort: system-reserved capture keys are often swallowed
        // before app monitors, but when they do arrive this hides a frame
        // earlier than process scan. No extra TCC; skip if the monitor is
        // refused.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, Self.isScreenshotHotkey(event) else { return }
            let now = CACurrentMediaTime()
            self.hotkeyArmedUntil = now + Self.hotkeyGraceSec
            self.fastPollUntil = max(self.fastPollUntil, self.hotkeyArmedUntil + 1.0)
            self.scheduleTimer(interval: Self.activePollInterval, tolerance: 0.005)
            self.refresh()
        }
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self else { return }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains(.command) && flags.contains(.shift) {
                self.fastPollUntil = max(self.fastPollUntil, CACurrentMediaTime() + 2.0)
                self.scheduleTimer(interval: Self.activePollInterval, tolerance: 0.005)
                self.refresh()
            }
        }
        refresh()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        currentPollInterval = 0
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
        let (cliRunning, uiRunning) = scanCaptureProcesses()
        if uiRunning {
            if uiSeenAt == nil { uiSeenAt = now }
        } else {
            uiSeenAt = nil
        }
        let recentlyStarted = uiSeenAt.map { now - $0 < Self.uiStartupGraceSec } ?? false
        let hotkeyArmed = now < hotkeyArmedUntil

        // Fast idle exit: no capture process, no armed hotkey, and not currently
        // active -> skip WindowServer IPC and LaunchServices completely.
        if !cliRunning && !uiRunning && !hotkeyArmed && !isActive {
            if !pidBundleCache.isEmpty {
                pidBundleCache.removeAll(keepingCapacity: true)
            }
            if now >= fastPollUntil {
                scheduleTimer(interval: Self.idlePollInterval, tolerance: 0.015)
            } else {
                scheduleTimer(interval: Self.activePollInterval, tolerance: 0.005)
            }
            return
        }

        scheduleTimer(interval: Self.activePollInterval, tolerance: 0.005)

        let active: Bool
        if cliRunning || recentlyStarted || hotkeyArmed {
            active = true
        } else {
            let candidates = copyHighLayerCandidateWindows()
            active = Self.isScreenshotUIActive(
                in: candidates,
                uiProcessRunning: uiRunning,
                cliProcessRunning: false,
                uiProcessRecentlyStarted: false,
                hotkeyArmed: false,
                bundleIDForPID: { [weak self] pid in
                    self?.cachedBundleID(for: pid)
                }
            )
        }
        guard active != isActive else { return }
        isActive = active
        dlog("[screenshot] built-in capture UI \(active ? "appeared" : "exited")")
        onChange?(active)
    }

    private func cachedBundleID(for pid: pid_t) -> String? {
        if let cached = pidBundleCache[pid] {
            return cached
        }
        let resolved = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        pidBundleCache[pid] = resolved
        return resolved
    }

    /// Reads on-screen windows via CoreFoundation without bridging every
    /// desktop/app window into Swift dictionaries, keeping only candidates
    /// above `lingeringMaxLayer`.
    private func copyHighLayerCandidateWindows() -> [[String: Any]] {
        guard let cfList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) else {
            return []
        }
        let count = CFArrayGetCount(cfList)
        guard count > 0 else { return [] }

        let layerKey = Unmanaged.passUnretained(kCGWindowLayer).toOpaque()
        let onscreenKey = Unmanaged.passUnretained(kCGWindowIsOnscreen).toOpaque()
        let alphaKey = Unmanaged.passUnretained(kCGWindowAlpha).toOpaque()
        let pidKey = Unmanaged.passUnretained(kCGWindowOwnerPID).toOpaque()
        let ownerKey = Unmanaged.passUnretained(kCGWindowOwnerName).toOpaque()

        var candidates: [[String: Any]] = []
        for index in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(cfList, index) else { continue }
            let dict = unsafeBitCast(rawPtr, to: CFDictionary.self)

            var layer = 0
            if let val = CFDictionaryGetValue(dict, layerKey) {
                layer = (unsafeBitCast(val, to: CFNumber.self) as NSNumber).intValue
            }
            guard layer > Self.lingeringMaxLayer else { continue }

            var onscreen = true
            if let val = CFDictionaryGetValue(dict, onscreenKey) {
                onscreen = CFBooleanGetValue(unsafeBitCast(val, to: CFBoolean.self))
            }
            guard onscreen else { continue }

            var alpha = 1.0
            if let val = CFDictionaryGetValue(dict, alphaKey) {
                alpha = (unsafeBitCast(val, to: CFNumber.self) as NSNumber).doubleValue
            }
            guard alpha > 0 else { continue }

            guard let pidVal = CFDictionaryGetValue(dict, pidKey) else { continue }
            let pid = (unsafeBitCast(pidVal, to: CFNumber.self) as NSNumber).intValue
            guard pid != ownPID else { continue }

            var entry: [String: Any] = [
                kCGWindowOwnerPID as String: pid,
                kCGWindowLayer as String: layer,
                kCGWindowIsOnscreen as String: onscreen,
                kCGWindowAlpha as String: alpha
            ]
            if let ownerVal = CFDictionaryGetValue(dict, ownerKey) {
                entry[kCGWindowOwnerName as String] = unsafeBitCast(ownerVal, to: CFString.self) as String
            }
            candidates.append(entry)
        }
        return candidates
    }

    private func scanCaptureProcesses() -> (cliRunning: Bool, uiRunning: Bool) {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        for _ in 0..<2 {
            guard let buf = procBuffer else { return (false, false) }
            var size = procBufferSize
            let rc = sysctl(&mib, 3, buf, &size, nil, 0)
            if rc == 0 {
                let count = size / MemoryLayout<kinfo_proc>.stride
                let procs = buf.assumingMemoryBound(to: kinfo_proc.self)
                var cliRunning = false
                var uiRunning = false
                for i in 0..<count {
                    withUnsafePointer(to: procs[i].kp_proc.p_comm) { commPtr in
                        let cStr = UnsafeRawPointer(commPtr).assumingMemoryBound(to: CChar.self)
                        let first = UInt8(bitPattern: cStr[0])
                        // Fast byte filter: 's' (0x73) or 'S' (0x53)
                        if first == 0x73 {
                            if strcmp(cStr, Self.screencaptureProcessName) == 0 {
                                cliRunning = true
                            } else if strcmp(cStr, Self.screencaptureUIProcessName) == 0 {
                                uiRunning = true
                            }
                        } else if first == 0x53 {
                            if strcmp(cStr, Self.screenshotLauncherProcessName) == 0 {
                                uiRunning = true
                            }
                        }
                    }
                    if cliRunning && uiRunning {
                        return (true, true)
                    }
                }
                return (cliRunning, uiRunning)
            }
            if errno == ENOMEM {
                let newSize = max(procBufferSize * 2, size + size / 4)
                procBuffer?.deallocate()
                procBuffer = UnsafeMutableRawPointer.allocate(
                    byteCount: newSize,
                    alignment: MemoryLayout<kinfo_proc>.alignment
                )
                procBufferSize = newSize
                continue
            }
            return (false, false)
        }
        return (false, false)
    }

    static func detectCaptureProcesses(in names: [String]) -> (cliRunning: Bool, uiRunning: Bool) {
        var cliRunning = false
        var uiRunning = false
        for name in names {
            if name == screencaptureProcessName {
                cliRunning = true
            } else if name == screencaptureUIProcessName || name == screenshotLauncherProcessName {
                uiRunning = true
            }
            if cliRunning && uiRunning { break }
        }
        return (cliRunning, uiRunning)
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
            let onscreen = window[kCGWindowIsOnscreen as String] as? Bool ?? true
            let alpha = window[kCGWindowAlpha as String] as? Double ?? 1
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            guard onscreen, alpha > 0, layer > lingeringMaxLayer else { continue }
            guard let pid = window[kCGWindowOwnerPID as String] as? Int else { continue }
            let owner = window[kCGWindowOwnerName as String] as? String
            if isCaptureOwner(name: owner, bundleID: nil), owner != screencaptureProcessName {
                return true
            }
            let bundleID = bundleIDForPID(pid_t(pid))
            guard isCaptureOwner(name: owner, bundleID: bundleID) else { continue }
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

    /// The CLI tool is not an `NSRunningApplication`. Scan process names.
    static func isScreencaptureCLIRunning(names: [String]? = nil) -> Bool {
        (names ?? runningProcessNames()).contains { $0 == screencaptureProcessName }
    }

    static func runningProcessNames() -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let capacity = size + size / 4
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: capacity,
            alignment: MemoryLayout<kinfo_proc>.alignment
        )
        defer { raw.deallocate() }
        var used = capacity
        guard sysctl(&mib, 3, raw, &used, nil, 0) == 0, used > 0 else { return [] }
        let count = used / MemoryLayout<kinfo_proc>.stride
        let procs = raw.assumingMemoryBound(to: kinfo_proc.self)
        var names: [String] = []
        names.reserveCapacity(count)
        for i in 0..<count {
            withUnsafePointer(to: procs[i].kp_proc.p_comm) { commPtr in
                let cStr = UnsafeRawPointer(commPtr).assumingMemoryBound(to: CChar.self)
                if cStr[0] != 0 {
                    names.append(String(cString: cStr))
                }
            }
        }
        return names
    }
}
