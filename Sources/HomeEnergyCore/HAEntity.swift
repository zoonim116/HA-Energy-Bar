import Foundation

/// State of one Home Assistant entity.
public struct HAEntity {
    public var state: String
    public var attributes: [String: Any]

    public init(_ state: String, _ attributes: [String: Any] = [:]) {
        self.state = state
        self.attributes = attributes
    }

    /// Numeric state; nil for `unavailable` / `unknown`.
    public var number: Double? { Double(state) }

    public var unit: String? { attributes["unit_of_measurement"] as? String }

    /// Power in kW, converting from W / MW by unit (W when not given).
    public var kilowatts: Double? {
        guard let v = number else { return nil }
        switch unit?.lowercased() {
        case "kw": return v
        case "mw": return v * 1000
        default: return v / 1000
        }
    }

    /// Energy in kWh (Wh / MWh converted, kWh when not given).
    public var kilowattHours: Double? {
        guard let v = number else { return nil }
        switch unit?.lowercased() {
        case "wh": return v / 1000
        case "mwh": return v * 1000
        default: return v
        }
    }
}

/// Applies a compressed `subscribe_entities` event:
/// `a` — added (full), `c` — changed (`+` new values, `-` removed attributes), `r` — removed.
public func applyEntityEvent(_ entities: inout [String: HAEntity], _ event: [String: Any]) {
    if let added = event["a"] as? [String: Any] {
        for (id, value) in added {
            guard let v = value as? [String: Any] else { continue }
            entities[id] = HAEntity(stringify(v["s"]), v["a"] as? [String: Any] ?? [:])
        }
    }
    if let changed = event["c"] as? [String: Any] {
        for (id, value) in changed {
            guard let diff = value as? [String: Any] else { continue }
            var e = entities[id] ?? HAEntity("unknown")
            let plus = diff["+"] as? [String: Any]
            let minus = diff["-"] as? [String: Any]
            for key in (minus?["a"] as? [String]) ?? [] { e.attributes.removeValue(forKey: key) }
            if let a = plus?["a"] as? [String: Any] { e.attributes.merge(a) { $1 } }
            if let s = plus?["s"], !(s is NSNull) { e.state = stringify(s) }
            entities[id] = e
        }
    }
    if let removed = event["r"] as? [String] {
        for id in removed { entities.removeValue(forKey: id) }
    }
}

/// HA sends states as strings, but be tolerant of numbers.
func stringify(_ value: Any?) -> String {
    switch value {
    case let s as String: return s
    case let n as NSNumber: return n.stringValue
    case nil, is NSNull: return "unknown"
    default: return "\(value!)"
    }
}
