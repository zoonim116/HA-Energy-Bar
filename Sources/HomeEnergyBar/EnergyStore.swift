import Foundation
import HomeEnergyCore

/// Live energy data: sensors detected from `/api/states`, kept live over
/// `subscribe_entities`; today's totals from recorder statistics every 5 minutes.
@MainActor @Observable
final class EnergyStore {
    enum Status: Equatable { case notConfigured, connecting, online, offline, unauthorized }

    private(set) var status: Status = .notConfigured
    private(set) var lastError: String?
    private(set) var snapshot: Snapshot?
    private(set) var totals: DayTotals?
    private(set) var updatedAt: Date?
    /// Sensors in use (Settings → Sensors shows them).
    private(set) var roles: [Role: String] = [:]
    /// All entity ids with their unit, for the sensor pickers.
    private(set) var entityIds: [String] = []
    private(set) var learned: (gridImportPositive: Bool, batteryChargePositive: Bool) = (true, true)

    /// Called after every change (menu bar title).
    @ObservationIgnored var onUpdate: (() -> Void)?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var client: HAClient?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var totalsLoop: Task<Void, Never>?
    @ObservationIgnored private var signs = SignLearner()
    @ObservationIgnored private var prefs: EnergyPrefs?
    @ObservationIgnored private var known: Set<String> = []
    @ObservationIgnored private var attempt = 0

    init(settings: SettingsStore) {
        self.settings = settings
    }

    /// (Re)connects with the current settings.
    func restart() {
        loop?.cancel()
        totalsLoop?.cancel()
        client?.close()
        client = nil
        prefs = nil
        signs = SignLearner()
        attempt = 0
        loop = Task { await runLoop() }
    }

    enum DemoScene: String, CaseIterable { case day, evening, night }

    /// Sample data for screenshots (`--render-preview`); `day` matches the mobile app's mockup.
    func loadDemo(_ scene: DemoScene = .day) {
        var s = Snapshot()
        let now = Date()
        switch scene {
        case .day:
            s.pv = 6.42; s.pv1 = 3.31; s.pv2 = 3.11; s.house = 3.08; s.battery = 1.2; s.soc = 78
            s.grid = -0.34; s.car = 1.8; s.hasCar = true; s.gen = 0.62; s.genSource = .micro; s.inverterTemp = 41
            s.sun = SunInfo(isUp: true, nextRising: now.addingTimeInterval(60_000), nextSetting: now.addingTimeInterval(15_000))
            s.forecastRemaining = 14
            totals = DayTotals(generation: 31.2, consumption: 18.4, imported: 2.3, exported: 12.6)
        case .evening:
            s.pv = 0.84; s.pv1 = 0.52; s.pv2 = 0.32; s.house = 2.65; s.battery = -1.4; s.soc = 64
            s.grid = 0.29; s.car = 0; s.hasCar = true; s.gen = 0.12; s.genSource = .micro; s.inverterTemp = 36
            s.sun = SunInfo(isUp: true, nextRising: now.addingTimeInterval(50_000), nextSetting: now.addingTimeInterval(2_700))
            s.forecastRemaining = 0.4
            totals = DayTotals(generation: 27.9, consumption: 22.1, imported: 2.6, exported: 9.8)
        case .night:
            s.pv = 0; s.pv1 = 0; s.pv2 = 0; s.house = 0.92; s.battery = -0.9; s.soc = 41
            s.grid = 0; s.gen = 0; s.genSource = .micro; s.inverterTemp = 28
            let cal = Calendar.current
            let sunrise = cal.date(bySettingHour: 7, minute: 20, second: 0, of: cal.date(byAdding: .day, value: 1, to: now)!)!
            s.sun = SunInfo(isUp: false, nextRising: sunrise, nextSetting: sunrise.addingTimeInterval(39_000))
            totals = DayTotals(generation: 31.2, consumption: 25.7, imported: 3.1, exported: 12.6)
        }
        snapshot = s
        // Header clock that fits the scene.
        let (h, m) = switch scene { case .day: (14, 0); case .evening: (18, 20); case .night: (23, 40) }
        updatedAt = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: now)
        status = .online
    }

    func refreshTotals() {
        Task { await loadTotals() }
    }

    private func runLoop() async {
        let backoff: [Double] = [1, 2, 5, 10, 30]
        while !Task.isCancelled {
            guard let conn = settings.connection else {
                set(.notConfigured)
                return
            }
            if status != .online { set(.connecting) }
            let client = HAClient(baseURL: conn.url, token: conn.token, headers: conn.headers)
            self.client = client
            do {
                let states = try await client.fetchStates()
                try Task.checkCancellation()
                known = Set(states.keys)
                entityIds = states.keys.sorted()
                roles = detectEntities(states, overrides: settings.overrides)
                client.onEntities = { [weak self, weak client] in
                    guard let self, let client, self.client === client else { return }
                    self.entitiesChanged(client.entities)
                }
                client.onAuthenticated = { [weak self] in self?.authenticated() }
                try await client.run(subscribe: Array(Set(roles.values).union(["sun.sun"])).sorted())
            } catch HAClient.Failure.unauthorized {
                lastError = HAClient.Failure.unauthorized.localizedDescription
                set(.unauthorized)
                return
            } catch {
                if Task.isCancelled { return }
                lastError = error.localizedDescription
            }
            totalsLoop?.cancel()
            if Task.isCancelled { return }
            set(.offline)
            try? await Task.sleep(for: .seconds(backoff[min(attempt, backoff.count - 1)]))
            attempt += 1
        }
    }

    private func set(_ s: Status) {
        guard status != s else { return }
        status = s
        onUpdate?()
    }

    private func authenticated() {
        attempt = 0
        lastError = nil
        set(.online)
        totalsLoop?.cancel()
        totalsLoop = Task {
            while !Task.isCancelled {
                await loadTotals()
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    private func entitiesChanged(_ e: [String: HAEntity]) {
        func kw(_ r: Role) -> Double? { roles[r].flatMap { e[$0]?.kilowatts } }
        let pv1 = kw(.pv1), pv2 = kw(.pv2)
        signs.observe(
            pv: kw(.pv) ?? ((pv1 == nil && pv2 == nil) ? nil : (pv1 ?? 0) + (pv2 ?? 0)),
            load: kw(.load), grid: kw(.grid), battery: kw(.batteryPower)
        )
        let grid = resolve(settings.gridSign, learned: signs.gridImportPositive(true))
        let battery = resolve(settings.batterySign, learned: signs.batteryChargePositive(true))
        learned = (grid, battery)
        snapshot = buildSnapshot(e, roles: roles, batteryChargePositive: battery, gridImportPositive: grid)
        updatedAt = Date()
        onUpdate?()
    }

    private func resolve(_ mode: SignMode, learned: Bool) -> Bool {
        switch mode {
        case .auto: learned
        case .plus: true
        case .minus: false
        }
    }

    /// Today's kWh: change of each meter since local midnight.
    private func loadTotals() async {
        guard let client else { return }
        do {
            if prefs == nil {
                do {
                    prefs = EnergyPrefs.parse(try await client.call(["type": "energy/get_prefs"]))
                } catch HAClient.Failure.command {
                    prefs = EnergyPrefs() // Energy dashboard not set up
                }
            }
            let meters = EnergyMeters.resolve(
                prefs: prefs ?? EnergyPrefs(), roles: roles,
                manual: Set(settings.overrides.keys), exists: { self.known.contains($0) }
            )
            guard !meters.all.isEmpty else { return }
            let now = Date()
            let start = Calendar.current.startOfDay(for: now)
            let iso = ISO8601DateFormatter()
            let result = try await client.call([
                "type": "recorder/statistics_during_period",
                "start_time": iso.string(from: start),
                "end_time": iso.string(from: now),
                "statistic_ids": meters.all,
                "period": "5minute",
                "types": ["change"],
                "units": ["energy": "kWh"],
            ])
            let sums = sumStatisticChanges(result)
            totals = meters.totals { id in sums[id] }
            onUpdate?()
        } catch {
            NSLog("HA totals: \(error)")
        }
    }
}
