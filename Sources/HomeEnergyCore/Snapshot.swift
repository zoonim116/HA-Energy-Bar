import Foundation

/// Device on the inverter's GEN port. A microinverter or a generator feeds the
/// inverter; SmartLoad is an output.
public enum GenSource: String, Sendable { case none, micro, generator, smartLoad }

/// The inverter's «GEN port» setting as HA shows it (Deye: `Generator Input`,
/// `SmartLoad Output`, `Micro INV Input`); nil — unknown.
public func parseGenPortMode(_ state: String?) -> GenSource? {
    let s = (state ?? "").lowercased()
    if s.contains("micro") || s.contains("микро") { return .micro }
    if s.contains("smart") || s.contains("load") || s.contains("нагруз") { return .smartLoad }
    if s.contains("gen") || s.contains("генер") { return .generator }
    return nil
}

/// Below 10 W a flow counts as idle.
public func flowOn(_ kw: Double) -> Bool { abs(kw) >= 0.01 }

/// Everything the menu bar shows. Powers are kW; nil = sensor missing/unavailable.
public struct Snapshot: Sendable {
    public var pv, pv1, pv2, house: Double?
    /// + charging, − discharging.
    public var battery: Double?
    /// State of charge, %.
    public var soc: Double?
    /// + import from the grid, − export to the grid.
    public var grid: Double?
    public var car: Double?
    public var hasCar = false
    /// GEN port power: + into the inverter; SmartLoad — the magnitude it takes.
    public var gen: Double?
    public var genSource: GenSource = .none
    public var inverterTemp: Double?
    public var sun: SunInfo?
    /// Solar forecast for the rest of today, kWh.
    public var forecastRemaining: Double?

    public init() {}

    /// Power the inverter passes: sun, GEN input, battery discharge, import.
    public var inverterThroughput: Double {
        let b = battery ?? 0, g = grid ?? 0
        let m = genSource == .smartLoad ? 0 : (gen ?? 0)
        let sun: Double = pv ?? 0
        let input: Double = max(m, 0) + max(-b, 0)
        return sun + input + max(g, 0)
    }
}

public struct SunInfo: Sendable {
    public var isUp: Bool
    public var nextRising: Date
    public var nextSetting: Date

    public init(isUp: Bool, nextRising: Date, nextSetting: Date) {
        self.isUp = isUp
        self.nextRising = nextRising
        self.nextSetting = nextSetting
    }
}

/// Sensors of the inverter's GEN port.
public struct GenPort: Sendable {
    public var micro, generator, mode: String?

    public init(micro: String? = nil, generator: String? = nil, mode: String? = nil) {
        self.micro = micro
        self.generator = generator
        self.mode = mode
    }

    /// With the port setting known the node is what it says; without it the
    /// device producing now, microinverter first, else whichever exists.
    public func pick(_ e: [String: HAEntity]) -> (id: String, source: GenSource)? {
        func exists(_ id: String?) -> Bool { id.map { e[$0] != nil } ?? false }
        if let source = parseGenPortMode(e[mode ?? ""]?.state) {
            let ids = source == .micro ? [micro, generator] : [generator, micro]
            let id = ids.first(where: exists) ?? (ids.first ?? nil) ?? mode
            return id.map { ($0, source) }
        }
        var options: [(id: String, source: GenSource)] = []
        if let micro, e[micro] != nil { options.append((micro, .micro)) }
        if let generator, e[generator] != nil { options.append((generator, .generator)) }
        return options.first { flowOn(e[$0.id]?.kilowatts ?? 0) } ?? options.first
    }
}

/// Entity map → snapshot.
public func buildSnapshot(
    _ e: [String: HAEntity],
    roles: [Role: String],
    batteryChargePositive: Bool,
    gridImportPositive: Bool,
    now: Date = Date()
) -> Snapshot {
    func entity(_ r: Role) -> HAEntity? { roles[r].flatMap { e[$0] } }
    func kw(_ r: Role) -> Double? { entity(r)?.kilowatts }
    func signed(_ r: Role, _ positive: Bool) -> Double? { kw(r).map { positive ? $0 : -$0 } }

    var s = Snapshot()
    s.pv1 = kw(.pv1)
    s.pv2 = kw(.pv2)
    s.pv = kw(.pv) ?? sumStrings(s.pv1, s.pv2)
    s.house = kw(.load)
    s.battery = signed(.batteryPower, batteryChargePositive)
    s.soc = entity(.batterySoc)?.number
    s.grid = signed(.grid, gridImportPositive)
    s.car = kw(.car)
    s.hasCar = entity(.car) != nil
    s.inverterTemp = entity(.inverterTemp)?.number

    let port = GenPort(micro: roles[.microPower], generator: roles[.genPower], mode: roles[.genPortMode])
    if let g = port.pick(e) {
        s.genSource = g.source
        let v = e[g.id]?.kilowatts
        s.gen = g.source == .smartLoad ? v.map(abs) : v
    }

    if let f = entity(.forecast), let v = f.number {
        s.forecastRemaining = f.unit?.lowercased() == "wh" ? v / 1000 : v
    }

    if let sun = e["sun.sun"],
       let rising = parseDate(sun.attributes["next_rising"]),
       let setting = parseDate(sun.attributes["next_setting"]) {
        s.sun = SunInfo(isUp: sun.state == "above_horizon", nextRising: rising, nextSetting: setting)
    }
    return s
}

/// PV1 + PV2 when there is no total sensor; nil when neither exists.
public func sumStrings(_ a: Double?, _ b: Double?) -> Double? {
    if a == nil && b == nil { return nil }
    let x: Double = a ?? 0
    let y: Double = b ?? 0
    return x + y
}

func parseDate(_ value: Any?) -> Date? {
    guard let s = value as? String else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

/// Learns sign conventions from the energy balance: sun + grid − battery ≈ load
/// (grid + import, battery + charging). A sign flips only after a clear majority.
public final class SignLearner {
    private var battery = 0
    private var grid = 0
    private let cap = 20

    public init() {}

    public func batteryChargePositive(_ fallback: Bool) -> Bool { battery == 0 ? fallback : battery > 0 }
    public func gridImportPositive(_ fallback: Bool) -> Bool { grid == 0 ? fallback : grid > 0 }

    /// Raw values in kW as reported by the sensors.
    public func observe(pv: Double?, load: Double?, grid g: Double?, battery bat: Double?) {
        guard let pv, let load, let g, let bat else { return }
        func residual(_ sg: Double, _ sb: Double) -> Double { abs(pv + sg * g - sb * bat - load) }
        let candidates = [(1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0)]
            .map { ($0.0, $0.1, residual($0.0, $0.1)) }
            .sorted { $0.2 < $1.2 }
        let (sg, sb, r) = candidates[0]
        // Only trust samples where the best reading is good and the components matter.
        if r > 0.3 + 0.1 * load { return }
        if abs(bat) > 0.15 && residual(sg, -sb) - r > 0.1 {
            battery = min(max(battery + Int(sb), -cap), cap)
        }
        if abs(g) > 0.15 && residual(-sg, sb) - r > 0.1 {
            grid = min(max(grid + Int(sg), -cap), cap)
        }
    }
}

// MARK: - Day totals

/// Meters picked in HA's Energy dashboard (`energy/get_prefs`).
public struct EnergyPrefs: Sendable {
    public var solar: [String] = []
    public var gridImport: [String] = []
    public var gridExport: [String] = []
    public var batteryIn: [String] = []
    public var batteryOut: [String] = []

    public init() {}

    public static func parse(_ result: Any?) -> EnergyPrefs {
        var p = EnergyPrefs()
        guard let dict = result as? [String: Any], let sources = dict["energy_sources"] as? [[String: Any]] else { return p }
        for s in sources {
            switch s["type"] as? String {
            case "solar":
                if let id = s["stat_energy_from"] as? String { p.solar.append(id) }
            case "grid":
                for f in s["flow_from"] as? [[String: Any]] ?? [] {
                    if let id = f["stat_energy_from"] as? String { p.gridImport.append(id) }
                }
                for f in s["flow_to"] as? [[String: Any]] ?? [] {
                    if let id = f["stat_energy_to"] as? String { p.gridExport.append(id) }
                }
                // Newer single-entry format.
                if let id = s["stat_energy_from"] as? String { p.gridImport.append(id) }
                if let id = s["stat_energy_to"] as? String { p.gridExport.append(id) }
            case "battery":
                if let id = s["stat_energy_to"] as? String { p.batteryIn.append(id) }
                if let id = s["stat_energy_from"] as? String { p.batteryOut.append(id) }
            default: break
            }
        }
        return p
    }
}

/// Statistic ids per role, summed (two solar arrays, two tariffs).
public struct EnergyMeters: Sendable {
    public var pv: [String] = []
    public var imports: [String] = []
    public var exports: [String] = []
    public var load: [String] = []
    public var batteryIn: [String] = []
    public var batteryOut: [String] = []

    public var all: [String] { Array(Set(pv + imports + exports + load + batteryIn + batteryOut)).sorted() }

    /// A meter picked by hand first, then the Energy dashboard, then the detected one.
    public static func resolve(prefs: EnergyPrefs, roles: [Role: String], manual: Set<Role>, exists: (String) -> Bool) -> EnergyMeters {
        func pick(_ role: Role, _ fromPrefs: [String]) -> [String] {
            if manual.contains(role) || fromPrefs.isEmpty {
                return roles[role].flatMap { exists($0) ? [$0] : nil } ?? []
            }
            return fromPrefs
        }
        var m = EnergyMeters()
        m.pv = pick(.pvEnergy, prefs.solar)
        m.imports = pick(.importEnergy, prefs.gridImport)
        m.exports = pick(.exportEnergy, prefs.gridExport)
        m.load = roles[.loadEnergy].flatMap { exists($0) ? [$0] : nil } ?? []
        m.batteryIn = prefs.batteryIn
        m.batteryOut = prefs.batteryOut
        return m
    }

    /// Day totals from per-meter values (nil = no data). Without a load meter
    /// consumption is HA's «home consumption»: solar + import − export + discharge − charge.
    public func totals(_ value: (String) -> Double?) -> DayTotals {
        func sum(_ ids: [String]) -> Double? {
            var out: Double?
            for id in ids {
                if let v = value(id) { out = (out ?? 0) + v }
            }
            return out
        }
        let pvV = sum(pv), imp = sum(imports), exp = sum(exports)
        var loadV = sum(load)
        if load.isEmpty, pvV != nil || imp != nil {
            // Split up: older Swift compilers time out type-checking it as one expression.
            let sources: Double = (pvV ?? 0) + (imp ?? 0)
            let battery: Double = (sum(batteryOut) ?? 0) - (sum(batteryIn) ?? 0)
            let home: Double = sources - (exp ?? 0) + battery
            loadV = max(0, home)
        }
        return DayTotals(generation: pvV, consumption: loadV, imported: imp, exported: exp)
    }
}

/// Today's energy, kWh.
public struct DayTotals: Sendable, Equatable {
    public var generation, consumption, imported, exported: Double?

    public init(generation: Double?, consumption: Double?, imported: Double?, exported: Double?) {
        self.generation = generation
        self.consumption = consumption
        self.imported = imported
        self.exported = exported
    }
}

/// `recorder/statistics_during_period` with `types: [change]` → sum per statistic id.
public func sumStatisticChanges(_ result: Any?) -> [String: Double] {
    guard let dict = result as? [String: Any] else { return [:] }
    var out: [String: Double] = [:]
    for (id, rows) in dict {
        guard let rows = rows as? [[String: Any]], !rows.isEmpty else { continue }
        out[id] = rows.reduce(0) { $0 + (($1["change"] as? NSNumber)?.doubleValue ?? 0) }
    }
    return out
}
