import AppKit

// Start the app directly with AppKit. A SwiftUI App scene would open a window at launch,
// but this app lives only in the menu bar.
@MainActor
enum Launcher {
    // NSApplication holds its delegate weakly, so keep a strong reference here.
    static var delegate: AppDelegate?

    static func run() {
        let app = NSApplication.shared
        delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

MainActor.assumeIsolated { Launcher.run() }
