import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// Starts Cursomo at login. Uses macOS Login Items when the app is properly
/// signed; otherwise writes a LaunchAgent for this copy.
@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var needsApproval = false
    @Published var errorMessage: String?

    private let agentLabel = "com.talal.cursorusage.login"
    private var cancellables = Set<AnyCancellable>()

    private var agentPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    private var agentInstalled: Bool {
        FileManager.default.fileExists(atPath: agentPlistURL.path)
    }

    init() {
        refresh()
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        needsApproval = status == .requiresApproval
        isEnabled = status == .enabled || agentInstalled
    }

    func setEnabled(_ on: Bool) {
        errorMessage = nil
        if on {
            if registerLoginItem() {
                refresh()
                if needsApproval { SMAppService.openSystemSettingsLoginItems() }
                return
            }
            do {
                try installAgent()
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            unregisterLoginItem()
            removeAgent()
        }
        refresh()
    }

    func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Returns true when macOS accepted the official login-item registration.
    private func registerLoginItem() -> Bool {
        do {
            try SMAppService.mainApp.register()
            let status = SMAppService.mainApp.status
            return status == .enabled || status == .requiresApproval
        } catch {
            return false
        }
    }

    private func unregisterLoginItem() {
        let status = SMAppService.mainApp.status
        guard status != .notFound, status != .notRegistered else { return }
        try? SMAppService.mainApp.unregister()
    }

    private func installAgent() throws {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            throw LaunchError("Cursomo needs to run from Cursomo.app")
        }
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
        ]
        let dir = agentPlistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: agentPlistURL, options: .atomic)

        let domain = "gui/\(getuid())"
        _ = try? runLaunchctl(["bootout", "\(domain)/\(agentLabel)"])
        try runLaunchctl(["bootstrap", domain, agentPlistURL.path])
        _ = try? runLaunchctl(["enable", "\(domain)/\(agentLabel)"])
    }

    private func removeAgent() {
        let domain = "gui/\(getuid())"
        _ = try? runLaunchctl(["bootout", "\(domain)/\(agentLabel)"])
        try? FileManager.default.removeItem(at: agentPlistURL)
    }

    private func runLaunchctl(_ args: [String]) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = args
        let err = Pipe()
        proc.standardError = err
        proc.standardOutput = Pipe()
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus == 0 { return }
        if args.first == "bootout" { return }
        let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        throw LaunchError(msg?.isEmpty == false ? msg! : "Could not update login item")
    }
}

private struct LaunchError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct LaunchAtLoginCompact: View {
    @ObservedObject var launch: LaunchAtLogin

    private var onColor: Color { Palette.usage(0) }

    var body: some View {
        HStack(spacing: 6) {
            Text("At login")
                .font(.caption)
                .foregroundStyle(.secondary)
            NeonSwitch(isOn: Binding(
                get: { launch.isEnabled },
                set: { launch.setEnabled($0) }
            ), onColor: onColor)
        }
        .help(subtitle)
        .animation(.easeInOut(duration: 0.25), value: launch.isEnabled)
        .onAppear { launch.refresh() }
    }

    private var subtitle: String {
        if launch.needsApproval { return "macOS is waiting for permission" }
        return launch.isEnabled ? "Opens when you log in" : "Starts only when you open it"
    }
}

/// Capsule switch with the same neon core as the usage ring.
struct NeonSwitch: View {
    @Binding var isOn: Bool
    var onColor: Color

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                isOn.toggle()
            }
        } label: {
            Capsule()
                .fill(isOn ? onColor.opacity(0.22) : Color.primary.opacity(0.10))
                .frame(width: 44, height: 26)
                .overlay(
                    Capsule()
                        .stroke(isOn ? onColor.opacity(0.55) : Color.primary.opacity(0.12), lineWidth: 1)
                )
                .overlay(alignment: isOn ? .trailing : .leading) {
                    ZStack {
                        Circle()
                            .fill(isOn ? onColor : Color.primary.opacity(0.42))
                            .shadow(color: isOn ? onColor.opacity(0.85) : .clear, radius: 7)
                        Circle()
                            .fill(.white)
                            .frame(width: 6, height: 6)
                            .opacity(isOn ? 0.9 : 0.25)
                    }
                    .frame(width: 20, height: 20)
                    .padding(3)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Launch at login")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}
