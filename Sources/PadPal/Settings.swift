import ServiceManagement
import SwiftUI

/// Opening PadPal at login, through the system's Login Items list.
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State private var login = LoginItem.status
    @State private var loginError: String?
    @State private var brightness: Double?     // while the slider is being dragged

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open PadPal at login", isOn: SwiftUI.Binding(
                    get: { login == .enabled || login == .requiresApproval },
                    set: { setLogin($0) }))
                if login == .requiresApproval {
                    hint("macOS needs you to allow PadPal in Login Items.", "Open Login Items") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
                if let loginError { hint(loginError, nil, nil) }
            }

            Section("Layouts") {
                Picker("When PadPal opens", selection: SwiftUI.Binding(
                    get: { state.config.startup }, set: { state.setStartupLayout($0) })) {
                    Text("Follow the front app").tag("follow")
                    Text("Use the layout picked last").tag("last")
                }
                Picker("Hold for Default layout", selection: SwiftUI.Binding(
                    get: { state.config.overrideKey }, set: { state.setOverrideKey($0) })) {
                    Text("Command").tag("cmd")
                    Text("Option").tag("alt")
                    Text("Control").tag("ctrl")
                    Text("Shift").tag("shift")
                    Text("Nothing").tag("none")
                }
            }

            Section {
                padLayer
                Picker("Rim on app switch", selection: SwiftUI.Binding(
                    get: { state.config.rimStyle }, set: { state.setRimStyle($0) })) {
                    Text("Off").tag("off")
                    Text("Instant").tag("instant")
                    Text("Fade").tag("fade")
                    Text("Rotate").tag("rotate")
                    Text("Sweep").tag("sweep")
                }
                brightnessRow
                Toggle("Turn the lights off when the Mac sleeps or locks", isOn: SwiftUI.Binding(
                    get: { state.config.darkWhenAsleep }, set: { state.setDarkWhenAsleep($0) }))
            } header: {
                Text("Pad and lighting")
            } footer: {
                if let m = state.message {
                    Text(m).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { login = LoginItem.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = LoginItem.status    // the user may have changed it in System Settings
        }
    }

    @ViewBuilder private var padLayer: some View {
        if state.connected && state.installed && state.padRead == .ok {
            Picker("Pad layer", selection: SwiftUI.Binding<Int>(
                get: { state.config.layer }, set: { state.chooseLayer($0) })) {
                LayerItems(state: state)
            }
        } else {
            LabeledContent("Pad layer") {
                if state.connected && state.padRead == .failed {
                    HStack {
                        Text("Couldn't read the pad").foregroundStyle(.secondary)
                        Button("Try again") { state.reload() }.controlSize(.small)
                    }
                } else {
                    Text(!state.connected ? "Plug in the pad to change this"
                         : state.padRead == .ok ? "Set up the pad from the menu-bar panel" : "Reading the pad…")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var brightnessRow: some View {
        let value = brightness ?? Double(state.config.brightness ?? state.padBrightness)
        return LabeledContent("Brightness") {
            HStack {
                Slider(value: SwiftUI.Binding(
                    get: { value },
                    set: { brightness = $0; state.setBrightness(Int($0.rounded()), save: false) }),
                       in: 10...255) { editing in
                    if !editing, let b = brightness {
                        state.setBrightness(Int(b.rounded()))
                        brightness = nil
                    }
                }
                .frame(width: 140)
                Text("\(Int((value / 255 * 100).rounded()))%")
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                Button("Reset") { state.setBrightness(nil) }
                    .controlSize(.small)
                    .disabled(state.config.brightness == nil)
                    .help("Go back to the pad's own brightness")
            }
        }
        .disabled(!state.connected)
    }

    private func setLogin(_ on: Bool) {
        do {
            try LoginItem.set(on)
            loginError = nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
        }
        login = LoginItem.status
    }

    private func hint(_ text: String, _ button: String?, _ action: (() -> Void)?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let button, let action { Button(button, action: action).controlSize(.small) }
        }
    }
}

struct AboutView: View {
    @ObservedObject var state: AppState

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        guard let build = info?["CFBundleVersion"] as? String, build != v else { return "Version \(v)" }
        return "Version \(v) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 88, height: 88)
            VStack(spacing: 3) {
                Text("PadPal").font(.title2.weight(.semibold))
                Text(version).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text("Per-app layouts and colors for the Work Louder Creator Micro.")
                .font(.callout).multilineTextAlignment(.center)

            VStack(spacing: 0) {
                row(state.connected, "Creator Micro",
                    state.connected ? (state.installed ? "Connected, PadPal on layer \(state.config.layer + 1)" : "Connected, not set up")
                                    : "Not connected")
                Divider()
                row(state.inputAccess, "Input Monitoring", state.inputAccess ? "Allowed" : "Needed to read the pad",
                    action: state.inputAccess ? nil : { state.openInputMonitoringSettings() })
                Divider()
                row(state.accessibility, "Accessibility", state.accessibility ? "Allowed" : "Needed to send shortcuts",
                    action: state.accessibility ? nil : { state.openAccessibilitySettings() })
            }
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.08)))

            HStack(spacing: 16) {
                Link("GitHub", destination: URL(string: "https://github.com/individual11/padpal")!)
                Link("MIT License", destination: URL(string: "https://github.com/individual11/padpal/blob/main/LICENSE")!)
            }
            .font(.callout)

            Text("An independent project, not affiliated with Work Louder.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { state.refreshPermissions() }
    }

    private func row(_ ok: Bool, _ name: String, _ detail: String, action: (() -> Void)? = nil) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.callout)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let action { Button("Open Settings", action: action).controlSize(.small) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}
