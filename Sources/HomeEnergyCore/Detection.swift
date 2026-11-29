import Foundation

/// What a sensor is used for. Defaults are the Deye via Solarman/Modbus names
/// from the mobile app; anything missing is auto-detected.
public enum Role: String, CaseIterable, Codable, Sendable {
    case pv, pv1, pv2, load, grid, batterySoc, batteryPower, car, inverterTemp
    case microPower, genPower, genPortMode
    case pvEnergy, loadEnergy, importEnergy, exportEnergy, forecast

    public var defaultEntity: String? {
        switch self {
        case .pv: "sensor.deye_pv_power"
        case .pv1: "sensor.deye_pv1_power"
        case .pv2: "sensor.deye_pv2_power"
        case .load: "sensor.deye_load_power"
        case .grid: "sensor.deye_grid_power"
        case .batterySoc: "sensor.deye_battery_soc"
        case .batteryPower: "sensor.deye_battery_power"
        case .car: "sensor.ev_charger_power"
        case .inverterTemp: "sensor.deye_radiator_temperature"
        case .pvEnergy: "sensor.deye_today_production"
        case .loadEnergy: "sensor.deye_today_load_consumption"
        case .importEnergy: "sensor.deye_today_energy_import"
        case .exportEnergy: "sensor.deye_today_energy_export"
        case .forecast: "sensor.energy_production_today_remaining"
        case .microPower, .genPower, .genPortMode: nil
        }
    }

    public var isMeter: Bool {
        [.pvEnergy, .loadEnergy, .importEnergy, .exportEnergy].contains(self)
    }
}

/// One entity as seen by auto-detection: id + friendly name as words, unit, classes.
public struct Candidate {
    public let id: String
    public let text: String
    public let unit: String
    public let deviceClass: String
    public let stateClass: String
    public let state: String
    public let options: [String]?

    public init(_ id: String, _ e: HAEntity) {
        self.id = id
        text = Candidate.normalize("\(Candidate.objectId(id)) \(e.attributes["friendly_name"] as? String ?? "")")
        unit = (e.unit ?? "").lowercased()
        deviceClass = e.attributes["device_class"] as? String ?? ""
        stateClass = e.attributes["state_class"] as? String ?? ""
        state = e.state
        options = (e.attributes["options"] as? [Any])?.map { stringify($0) }
    }

    public var domain: String { String(id.prefix { $0 != "." }) }
    var isEnergy: Bool { deviceClass == "energy" || ["kwh", "wh", "mwh"].contains(unit) }
    var isMeter: Bool { isEnergy && (stateClass == "total_increasing" || stateClass == "total") }
    var isPower: Bool { deviceClass == "power" || ["w", "kw", "mw"].contains(unit) }

    func has(_ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    func ownedBy(_ prefix: String?) -> Bool {
        guard let prefix else { return false }
        return Candidate.objectId(id).hasPrefix(prefix)
    }

    static func normalize(_ s: String) -> String {
        let words = s.lowercased()
            .replacingOccurrences(of: "[^a-z0-9а-яё%]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return " \(words) "
    }

    /// `sensor.inverter_pv_power` → `inverter_pv_power`.
    static func objectId(_ id: String) -> String {
        guard let dot = id.firstIndex(of: ".") else { return id }
        return String(id[id.index(after: dot)...])
    }
}

/// The device part shared by several entities' object ids:
/// `living_room_deye_pv_power` + `living_room_deye_load_power` → `living_room_deye_`.
func devicePrefix(_ ids: [String]) -> String? {
    let words = ids.map { Candidate.objectId($0).split(separator: "_").map(String.init) }
    guard let first = words.first else { return nil }
    if words.count == 1 { return first.first.map { "\($0)_" } }
    var common: [String] = []
    for i in 0..<max(0, first.count - 1) {
        let w = first[i]
        if words.contains(where: { $0.count <= i + 1 || $0[i] != w }) { break }
        common.append(w)
    }
    return common.isEmpty ? nil : common.joined(separator: "_") + "_"
}

/// Best-scoring candidate (score nil = no match); ties go to the shorter id.
/// [configured] wins when it exists; entities of the device [prefix] get a bonus.
func pickEntity(
    _ states: [String: HAEntity],
    _ candidates: [Candidate],
    configured: String?,
    prefix: String? = nil,
    _ score: (Candidate) -> Int?
) -> String? {
    if let configured, states[configured] != nil { return configured }
    var top: Candidate?
    var topScore = -1
    for c in candidates {
        guard var s = score(c) else { continue }
        if c.ownedBy(prefix) { s += 5 }
        if s > topScore || (s == topScore && c.id.count < (top?.id.count ?? .max)) {
            top = c
            topScore = s
        }
    }
    return top?.id
}

/// Finds the inverter sensors among all entities (same rules as the mobile app).
/// [overrides] — entities chosen by hand in Settings; they win when they exist.
public func detectEntities(_ states: [String: HAEntity], overrides: [Role: String] = [:]) -> [Role: String] {
    let all = states.keys.sorted().map { Candidate($0, states[$0]!) }
    let sensors = all.filter { $0.domain == "sensor" }

    func best(_ role: Role, prefix: String? = nil, among: [Candidate]? = nil, _ score: (Candidate) -> Int?) -> String? {
        pickEntity(states, among ?? sensors, configured: overrides[role] ?? role.defaultEntity, prefix: prefix, score)
    }

    var out: [Role: String] = [:]
    out[.pv] = best(.pv, scorePv)
    out[.load] = best(.load, scoreLoad)
    out[.grid] = best(.grid, scoreGrid)
    let prefix = devicePrefix([out[.pv], out[.load], out[.grid]].compactMap { $0 })

    out[.pv1] = best(.pv1, prefix: prefix) { scoreString($0, 1) }
    out[.pv2] = best(.pv2, prefix: prefix) { scoreString($0, 2) }
    out[.batterySoc] = best(.batterySoc, prefix: prefix, scoreSoc)
    out[.batteryPower] = best(.batteryPower, prefix: prefix, scoreBatteryPower)
    out[.car] = best(.car, scoreCar)
    out[.inverterTemp] = best(.inverterTemp, prefix: prefix) { scoreTemperature($0, prefix) }
    out[.pvEnergy] = best(.pvEnergy, prefix: prefix, scorePvEnergy)
    out[.loadEnergy] = best(.loadEnergy, prefix: prefix, scoreLoadEnergy)
    out[.importEnergy] = best(.importEnergy, prefix: prefix, scoreImportEnergy)
    out[.exportEnergy] = best(.exportEnergy, prefix: prefix, scoreExportEnergy)
    out[.forecast] = best(.forecast, scoreForecast)
    out[.microPower] = best(.microPower, prefix: prefix, scoreMicroPower)
    out[.genPower] = best(.genPower, prefix: prefix, scoreGenPower)
    out[.genPortMode] = best(.genPortMode, prefix: prefix, among: all, scoreGenPortMode)
    return out
}

// MARK: - Scores (ported from entity_detection.dart / device_entities.dart)

// Limits, settings or per-phase sensors — never the live total.
private let notLive = #" (max|min|limit|rated|setting|peak|l1|l2|l3|phase|ct|external|internal|frequency|voltage|current) "#
// Meters for other periods, prices and forecasts — not today's measured energy.
private let notMeter = #" (week|weekly|month|monthly|year|yearly|yesterday|tomorrow|hour|forecast|remaining|estimate|estimated|solcast|cost|price|compensation|l1|l2|l3|phase) "#
private let setting = #" (max|min|limit|rated|setting|set|target|threshold|cutoff|shutdown|restart|low|high|equalization|float|absorption|protect|protection) "#
private let micro = #" (micro|microinverter|micro inverter|hoymiles|apsystems|enphase|opendtu|ahoy|ahoydtu) "#
private let gen = #" (gen|generator|genset) "#

private func b(_ v: Bool, _ score: Int) -> Int { v ? score : 0 }

func scorePv(_ c: Candidate) -> Int? {
    guard c.isPower, c.has(#" (pv|solar|photovoltaic|production) "#),
          !c.has(#" (pv|mppt|string|dc) ?\d "#), !c.has(notLive) else { return nil }
    return b(c.has(" total "), 1) + b(c.has(" (pv|solar) power "), 2)
}

func scoreString(_ c: Candidate, _ n: Int) -> Int? {
    guard c.isPower, c.has(" (pv|mppt|string|dc) ?\(n) "), !c.has(notLive) else { return nil }
    return b(c.has(" power "), 1)
}

func scoreLoad(_ c: Candidate) -> Int? {
    guard c.isPower, c.has(" (load|consumption|house) "),
          !c.has(" (ups|smart|backup|gen|generator) "), !c.has(notLive) else { return nil }
    return b(c.has(" total "), 1) + b(c.has(" load power "), 2)
}

func scoreGrid(_ c: Candidate) -> Int? {
    guard c.isPower, c.has(" grid "), !c.has(notLive) else { return nil }
    return b(c.has(" total "), 1) + b(c.has(" grid power "), 2)
}

func scoreBatteryPower(_ c: Candidate) -> Int? {
    guard c.isPower, c.has(" (battery|bms) "),
          !c.has(" (charge|charging|discharge|discharging) (limit|current)"), !c.has(notLive) else { return nil }
    return b(c.has(" battery power "), 2)
}

func scoreSoc(_ c: Candidate) -> Int? {
    guard c.unit == "%", c.deviceClass == "battery" || c.has(" (soc|state of charge|battery) "),
          !c.has(" (soh|health|max|min|limit|shutdown|low|restart|capacity|grid charge|setting) ") else { return nil }
    return b(c.has(" soc ") || c.has(" state of charge "), 2) + b(c.has(" battery "), 1)
}

func scoreTemperature(_ c: Candidate, _ inverterPrefix: String?) -> Int? {
    guard c.unit == "°c" || c.deviceClass == "temperature", c.has(" temp(erature)? "),
          !c.has(" (battery|bms) ") else { return nil }
    let inverterWord = c.has(" (radiator|heat ?sink|dc|inverter|igbt|ac) ")
    if !c.ownedBy(inverterPrefix) && (!inverterWord || c.has(" (outdoor|room|weather) ")) { return nil }
    return b(inverterWord, 2)
}

func scoreCar(_ c: Candidate) -> Int? {
    guard c.isPower, c.has(" (ev|charger|wallbox|car|evse|charging station) "), !c.has(notLive) else { return nil }
    return b(c.has(" charg"), 1)
}

private func meterScore(_ c: Candidate) -> Int {
    b(c.has(" (today|daily|day) "), 2) + b(c.has(" total "), 1)
}

func scorePvEnergy(_ c: Candidate) -> Int? {
    guard c.isMeter, c.has(" (pv|solar|production|generation|yield) "),
          !c.has(#" (pv|mppt|string|dc) ?\d "#), !c.has(" (grid|load|battery|gen|generator) "),
          !c.has(notMeter) else { return nil }
    return meterScore(c)
}

func scoreLoadEnergy(_ c: Candidate) -> Int? {
    guard c.isMeter, c.has(" (load|consumption|house|home) "),
          !c.has(" (grid|ups|smart|backup|gen|generator|battery|ev|car|charger) "),
          !c.has(notMeter) else { return nil }
    return meterScore(c) + b(c.has(" load "), 1)
}

func scoreImportEnergy(_ c: Candidate) -> Int? {
    guard c.isMeter, c.has(" (import|imported|bought|purchased|buy|from grid) "),
          !c.has(" (export|exported|sold|sell|battery) "), !c.has(notMeter) else { return nil }
    return meterScore(c) + b(c.has(" grid "), 1)
}

func scoreExportEnergy(_ c: Candidate) -> Int? {
    guard c.isMeter, c.has(" (export|exported|sold|sell|feed ?in|to grid) "),
          !c.has(" (import|imported|bought|purchased|battery) "), !c.has(notMeter) else { return nil }
    return meterScore(c) + b(c.has(" grid "), 1)
}

func scoreForecast(_ c: Candidate) -> Int? {
    guard c.isEnergy, c.has(" remaining "), c.has(" (forecast|production|solcast|solar|pv) "),
          !c.has(" (tomorrow|battery) ") else { return nil }
    return b(c.has(" today "), 1)
}

func scoreMicroPower(_ c: Candidate) -> Int? {
    guard c.isPower, c.has(micro), !c.has(setting) else { return nil }
    return b(c.has(" (ac|output|total) "), 1)
}

func scoreGenPower(_ c: Candidate) -> Int? {
    guard c.isPower, c.has(gen), !c.has(micro), !c.has(setting),
          !c.has(" (l ?2|phase ?2|ph ?2) "), !c.has(" (l ?3|phase ?3|ph ?3) ") else { return nil }
    return b(c.has(" power "), 1)
}

/// The inverter's «GEN port» setting, read from its select (or a sensor mirroring it).
func scoreGenPortMode(_ c: Candidate) -> Int? {
    guard c.unit.isEmpty, ["select", "input_select", "sensor"].contains(c.domain),
          c.has(gen), c.has(" (port|mode|use|usage|function) ") else { return nil }
    let options = [c.state] + (c.options ?? [])
    return options.contains { parseGenPortMode($0) != nil } ? 1 : 0
}
