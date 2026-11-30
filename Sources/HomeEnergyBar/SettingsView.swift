import HomeEnergyCore
import SwiftUI

struct SettingsView: View {
    @Bindable var settings: SettingsStore
    let store: EnergyStore

    @State private var url = ""
    @State private var token = ""
    @State private var cfId = ""
    @State private var cfSecret = ""
    @State private var overrides: [Role: String] = [:]
    @State private var launchAtLogin = false

    var body: some View {
        Form {
            Section(L.connection) {
                TextField(L.serverURL, text: $url, prompt: Text("http://homeassistant.local:8123"))
                SecureField(L.token, text: $token)
                Text(L.tokenHint).font(.caption).foregroundStyle(.secondary)
                DisclosureGroup(L.cloudflare) {
                    TextField("CF-Access-Client-Id", text: $cfId)
                    SecureField("CF-Access-Client-Secret", text: $cfSecret)
                }
                HStack {
                    statusText
                    Spacer()
                    Button(L.saveConnect, action: apply).keyboardShortcut(.defaultAction)
                }
            }

            Section(L.menuBar) {
                ForEach(MenuItem.allCases) { item in
                    Toggle(L.item(item), isOn: Binding(
                        get: { settings.menuItems.contains(item) },
                        set: { on in
                            var set = Set(settings.menuItems)
                            if on { set.insert(item) } else { set.remove(item) }
                            settings.menuItems = MenuItem.allCases.filter(set.contains)
                        }
                    ))
                }
                Toggle(L.showIcons, isOn: $settings.showIcons)
                Picker(L.units, selection: $settings.useWatts) {
                    Text(L.kW).tag(false)
                    Text(L.W).tag(true)
                }
                .pickerStyle(.segmented)
                Picker(L.color, selection: $settings.phosphor) {
                    ForEach(Phosphor.allCases) { Text(L.phosphor($0)).tag($0) }
                }
                Toggle(L.launchAtLogin, isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in settings.launchAtLogin = on }
            }

            Section(L.signs) {
                Picker(L.gridSign, selection: $settings.gridSign) {
                    Text("\(L.auto) (\(store.learned.gridImportPositive ? L.importWord : L.exportWord))").tag(SignMode.auto)
                    Text(L.importWord).tag(SignMode.plus)
                    Text(L.exportWord).tag(SignMode.minus)
                }
                Picker(L.batterySign, selection: $settings.batterySign) {
                    Text("\(L.auto) (\(store.learned.batteryChargePositive ? L.chargeWord : L.dischargeWord))").tag(SignMode.auto)
                    Text(L.chargeWord).tag(SignMode.plus)
                    Text(L.dischargeWord).tag(SignMode.minus)
                }
            }

            Section {
                ForEach(Role.allCases, id: \.self) { role in
                    TextField(role.rawValue, text: Binding(
                        get: { overrides[role] ?? "" },
                        set: { overrides[role] = $0.isEmpty ? nil : $0 }
                    ), prompt: Text(store.roles[role] ?? "—"))
                    .font(.system(size: 12, design: .monospaced))
                }
            } header: {
                Text(L.sensors)
            } footer: {
                Text(L.sensorsHint).font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        .onAppear {
            url = settings.baseURL
            token = settings.token
            cfId = settings.cfClientId
            cfSecret = settings.cfClientSecret
            overrides = settings.overrides
            launchAtLogin = settings.launchAtLogin
        }
    }

    /// Coloured dot + state: green online, orange connecting, red token rejected, grey offline.
    @ViewBuilder
    private var statusText: some View {
        let (color, label): (Color, String) = switch store.status {
        case .online: (.green, L.online)
        case .connecting: (.orange, "\(L.connecting)…")
        case .unauthorized: (.red, L.unauthorized)
        case .offline: (.gray, "\(L.offline)\(store.lastError.map { " — \($0)" } ?? "")")
        case .notConfigured: (.clear, "")
        }
        if store.status != .notConfigured {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }

    private func apply() {
        settings.baseURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if token != settings.token { settings.token = token.trimmingCharacters(in: .whitespacesAndNewlines) }
        settings.cfClientId = cfId
        if cfSecret != settings.cfClientSecret { settings.cfClientSecret = cfSecret }
        settings.overrides = overrides.compactMapValues {
            let v = $0.trimmingCharacters(in: .whitespaces)
            return v.isEmpty ? nil : v
        }
        store.restart()
    }
}
