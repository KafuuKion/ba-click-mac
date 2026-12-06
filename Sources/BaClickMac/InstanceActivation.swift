import Foundation

/// Cross-process request to open the settings panel.
///
/// A second launch cannot talk to the already-running instance directly. It
/// posts a distributed notification just before exiting; the running instance
/// observes the same name on the main thread and opens the existing panel.
enum InstanceActivation {
    /// Stable notification name shared by every copy of the app. Keep it
    /// reverse-DNS style so it cannot collide with unrelated apps.
    static let showSettingsNotification = Notification.Name("local.ba-click-mac.show-settings")

    /// Ask the running instance to show its settings panel. Safe to call from
    /// a process that is about to exit and has no run loop: the notification is
    /// delivered immediately.
    static func requestShowSettings() {
        DistributedNotificationCenter.default().postNotificationName(
            showSettingsNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
