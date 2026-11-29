import Foundation
import HomeEnergyCore
import Security
import ServiceManagement

/// Values shown in the menu bar, in this order.
enum MenuItem: String, CaseIterable, Codable, Identifiable {
    case pv, pvTotal, load, battery, batteryPower, grid, gen, car, temp
    var id: String { rawValue }
}

enum Phosphor: String, CaseIterable, Codable, Identifiable {
    case green, amber, ice
    var id: String { rawValue }
}

/// Sign convention: learned from the energy balance, or set by hand.
enum SignMode: String, CaseIterable, Codable, Identifiable {
    case auto, plus, minus
    var id: String { rawValue }
}

struct Connection {
    let url: URL
    let token: String
    let headers: [String: String]
}

@MainActor @Observable
final class SettingsStore {
    private let defaults = UserDefaults.standard

    var baseURL: String { didSet { defaults.set(baseURL, forKey: "baseURL") } }
    var cfClientId: String { didSet { defaults.set(cfClientId, forKey: "cfClientId") } }
    var token: String { didSet { Keychain.set(token, account: "token") } }
    var cfClientSecret: String { didSet { Keychain.set(cfClientSecret, account: "cfClientSecret") } }

    var menuItems: [MenuItem] { didSet { save(menuItems, "menuItems") } }
    var showIcons: Bool { didSet { defaults.set(showIcons, forKey: "showIcons") } }
    var useWatts: Bool { didSet { defaults.set(useWatts, forKey: "useWatts") } }
    var phosphor: Phosphor { didSet { defaults.set(phosphor.rawValue, forKey: "phosphor") } }
    /// Role → entity chosen by hand; empty → auto-detect.
    var overrides: [Role: String] { didSet { save(overrides.mapKeys(\.rawValue), "overrides") } }
    /// `plus` = `+` means import (grid) / charging (battery).
    var gridSign: SignMode { didSet { defaults.set(gridSign.rawValue, forKey: "gridSign") } }
    var batterySign: SignMode { didSet { defaults.set(batterySign.rawValue, forKey: "batterySign") } }

    init() {
        baseURL = defaults.string(forKey: "baseURL") ?? ""
        cfClientId = defaults.string(forKey: "cfClientId") ?? ""
        token = Keychain.get("token") ?? ""
        cfClientSecret = Keychain.get("cfClientSecret") ?? ""
        menuItems = Self.load("menuItems") ?? [.pv, .load, .battery, .grid]
        showIcons = defaults.object(forKey: "showIcons") as? Bool ?? true
        useWatts = defaults.bool(forKey: "useWatts")
        phosphor = Phosphor(rawValue: defaults.string(forKey: "phosphor") ?? "") ?? .green
        let raw: [String: String] = Self.load("overrides") ?? [:]
        overrides = Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in Role(rawValue: k).map { ($0, v) } })
        gridSign = SignMode(rawValue: defaults.string(forKey: "gridSign") ?? "") ?? .auto
        batterySign = SignMode(rawValue: defaults.string(forKey: "batterySign") ?? "") ?? .auto
    }

    var connection: Connection? {
        var text = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") { text = "http://\(text)" }
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.host != nil, !t.isEmpty else { return nil }
        var headers: [String: String] = [:]
        let id = cfClientId.trimmingCharacters(in: .whitespaces)
        let secret = cfClientSecret.trimmingCharacters(in: .whitespaces)
        if !id.isEmpty, !secret.isEmpty {
            headers = ["CF-Access-Client-Id": id, "CF-Access-Client-Secret": secret]
        }
        return Connection(url: url, token: t, headers: headers)
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Launch at login: \(error)")
            }
        }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

extension Dictionary {
    func mapKeys<K: Hashable>(_ f: (Key) -> K) -> [K: Value] {
        Dictionary<K, Value>(uniqueKeysWithValues: map { (f($0.key), $0.value) })
    }
}

/// Secrets (token, Cloudflare secret) in the login keychain.
enum Keychain {
    private static let service = "HomeEnergyBar"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}
