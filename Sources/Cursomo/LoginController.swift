import AppKit
import WebKit

/// Opens a Cursor sign-in window and captures the WorkosCursorSessionToken cookie once the user is logged in.
@MainActor
final class LoginController {
    private var window: NSWindow?
    private var webView: WKWebView?
    private var poll: Timer?
    private var onToken: ((String) -> Void)?

    func open(onToken: @escaping (String) -> Void) {
        self.onToken = onToken

        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Clear old cookies first so the token we capture comes from this sign-in.
        WKWebsiteDataStore.default().removeData(ofTypes: [WKWebsiteDataTypeCookies],
                                                modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in self?.showWindow() }
        }
    }

    private func showWindow() {
        guard window == nil else { return }

        let web = WKWebView(frame: .zero)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 720),
                           styleMask: [.titled, .closable, .resizable],
                           backing: .buffered,
                           defer: false)
        win.title = "Sign in"
        win.isReleasedWhenClosed = false
        win.contentView = web
        win.center()

        webView = web
        window = win

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                               object: win,
                                               queue: .main) { [weak self] _ in
            Task { @MainActor in self?.windowClosed() }
        }

        web.load(URLRequest(url: URL(string: "https://cursor.com/dashboard")!))
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        poll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForToken() }
        }
    }

    private func checkForToken() {
        guard let web = webView else { return }
        web.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            let value = cookies.first {
                $0.name == "WorkosCursorSessionToken" && $0.domain.hasSuffix("cursor.com")
            }?.value
            guard let value, !value.isEmpty else { return }
            Task { @MainActor in self?.finish(with: value) }
        }
    }

    private func finish(with token: String) {
        guard let callback = onToken else { return }
        onToken = nil
        poll?.invalidate()
        poll = nil
        callback(token)
        window?.close()
    }

    private func windowClosed() {
        poll?.invalidate()
        poll = nil
        webView = nil
        window = nil
        onToken = nil
    }
}
