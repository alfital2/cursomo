import AppKit
import Sparkle

/// Checks for new versions with Sparkle. The feed URL and the public signing key live in Info.plist.
@MainActor
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    static let shared = Updater()

    private var controller: SPUStandardUpdaterController?

    private override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true,
                                                  updaterDelegate: nil,
                                                  userDriverDelegate: self)
    }

    /// Starts the updater. Call once at launch.
    func start() {}

    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }

    // This is a menu bar app, so let Sparkle remind about scheduled updates gently
    // instead of popping a window over whatever the user is doing.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
