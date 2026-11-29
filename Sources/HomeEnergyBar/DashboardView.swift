import HomeEnergyCore
import SwiftUI

/// The popover under the menu bar item: the mobile app's «Обзор» in compact form.
struct DashboardView: View {
    let store: EnergyStore
    let settings: SettingsStore
    var openSettings: () -> Void
    var quit: () -> Void
    /// Colour for screenshots; nil — the one from Settings.
    var phosphor: Phosphor? = nil

    private var p: Palette { Palette(phosphor ?? settings.phosphor) }
    private var f: PowerFormat { PowerFormat(watts: settings.useWatts) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            switch store.status {
            case .notConfigured:
                message(L.notConfigured)
            case .unauthorized where store.snapshot == nil:
                message(store.lastError ?? L.unauthorized)
            default:
                if let s = store.snapshot {
                    flowCard(s)
                    if let line = sunLine(s) { card { text(line, 11, p.ink2).frame(maxWidth: .infinity, alignment: .leading) } }
                    totalsCard
                } else {
                    message(store.lastError ?? "\(L.connecting)…")
                }
            }
            footer
        }
        .padding(16)
        .frame(width: 360)
        .background(DotGrid(color: p.ink4.opacity(0.6)).background(p.bg))
        .environment(\.colorScheme, .dark)
    }

    // MARK: header / footer

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                text(L.home, 20, p.ink, .bold).shadow(color: p.ink.opacity(0.45), radius: 6)
                HStack(spacing: 6) {
                    Circle().fill(store.status == .online ? p.ink : p.ink3).frame(width: 7, height: 7)
                        .shadow(color: p.ink.opacity(store.status == .online ? 0.6 : 0), radius: 3)
                    text(statusLine, 11, p.ink2)
                }
            }
            Spacer()
            iconButton("arrow.clockwise", L.refresh) { store.restart() }
            iconButton("gearshape", L.settings, action: openSettings)
        }
    }

    private var statusLine: String {
        let state = switch store.status {
        case .online: L.online
        case .connecting: L.connecting
        case .unauthorized: L.unauthorized
        case .offline, .notConfigured: L.offline
        }
        guard let at = store.updatedAt else { return state }
        return "\(state) · \(at.formatted(date: .omitted, time: .shortened))"
    }

    private var footer: some View {
        HStack {
            Button(L.settings, action: openSettings)
            Spacer()
            Button(L.quit, action: quit)
        }
        .buttonStyle(.plain)
        .font(Mono.font(11))
        .foregroundStyle(p.ink2)
    }

    // MARK: cards

    private func flowCard(_ s: Snapshot) -> some View {
        card {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    tile("solar_panel", "sun.max", f.value(s.pv), "\(L.sun)", unit: f.unit,
                         sub: s.pv1 == nil && s.pv2 == nil ? nil : "PV1 \(f.value(s.pv1)) · PV2 \(f.value(s.pv2))",
                         on: flowOn(s.pv ?? 0))
                    tile("house", "house", f.value(s.house), "\(L.house)", unit: f.unit, on: true)
                }
                GridRow {
                    tile(nil, "battery", s.soc.map { "\(Int($0.rounded()))%" } ?? "—",
                         batteryLabel(s.battery), sub: "\(f.signed(s.battery.map { -$0 })) \(f.unit)" /* + discharging, − charging */,
                         on: flowOn(s.battery ?? 0), level: s.soc)
                    tile("grid_pylon", "bolt", f.value(s.grid), "\(gridLabel(s.grid))", unit: f.unit,
                         on: flowOn(s.grid ?? 0))
                }
                if s.genSource != .none || s.hasCar {
                    GridRow {
                        if s.genSource != .none {
                            tile(genIcon(s.genSource), genSymbol(s.genSource), f.value(s.gen), "\(genLabel(s.genSource))", unit: f.unit,
                                 on: flowOn(s.gen ?? 0))
                        } else { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                        if s.hasCar {
                            tile("car", "car", f.value(s.car), "\(L.ev)", unit: f.unit, on: flowOn(s.car ?? 0))
                        } else { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                    }
                }
                GridRow {
                    HStack(spacing: 8) {
                        LineIcon(name: "inverter", fallback: "cpu", size: 18).foregroundStyle(p.ink2)
                        text("\(L.inverter) · \(f.value(s.inverterThroughput)) \(f.unit)", 11, p.ink2)
                        Spacer()
                        if let t = s.inverterTemp { text("\(Int(t.rounded()))°", 11, p.ink2) }
                    }
                    .gridCellColumns(2)
                }
            }
        }
    }

    private var totalsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                text(L.today, 10, p.ink2, .medium).tracking(1)
                HStack(alignment: .top) {
                    total(L.generation, store.totals?.generation)
                    total(L.consumption, store.totals?.consumption)
                    total(L.imported, store.totals?.imported)
                    total(L.exported, store.totals?.exported)
                }
                text(L.kwhNote, 9, p.ink3)
            }
        }
    }

    private func total(_ label: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            text(label, 10, p.ink2)
            text(kwh(v), 16, p.ink, .bold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sunLine(_ s: Snapshot) -> String? {
        guard let sun = s.sun else { return nil }
        var parts: [String] = []
        if sun.isUp {
            let left = max(0, Int(sun.nextSetting.timeIntervalSinceNow / 60))
            parts.append(L.sunsetIn(String(format: "%d:%02d", left / 60, left % 60)))
        } else {
            parts.append(L.sunriseAt(sun.nextRising.formatted(date: .omitted, time: .shortened)))
        }
        if let f = s.forecastRemaining, sun.isUp, f >= 0.05 {
            parts.append(L.forecastLeft(String(format: f >= 10 ? "%.0f" : "%.1f", f)))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: pieces

    private func tile(_ icon: String?, _ symbol: String, _ value: String, _ label: String,
                      unit: String? = nil, sub: String? = nil, on: Bool, level: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let level { BatteryGlyph(level: level / 100) }
                else if let icon { LineIcon(name: icon, fallback: symbol, size: 24) }
                else { Image(systemName: symbol).font(.system(size: 19, weight: .light)).frame(height: 24) }
            }
            .foregroundStyle(on ? p.ink : p.ink3)
            .shadow(color: p.ink.opacity(on ? 0.45 : 0), radius: 4)
            .padding(.bottom, 2)
            // Unit right after the digits, smaller, on the same baseline.
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                text(value, 22, on ? p.ink : p.ink2, .bold)
                if let unit, value != "—" { text(unit, 12, p.ink2, .medium) }
            }
                .shadow(color: p.ink.opacity(on ? 0.4 : 0), radius: 5)
            text(label, 10, p.ink2)
            if let sub { text(sub, 10, p.ink2) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(p.bg.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.ink4, lineWidth: 1))
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(p.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.ink3.opacity(0.7), lineWidth: 1))
    }

    private func message(_ s: String) -> some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                text(s, 12, p.ink2)
                if store.status == .notConfigured || store.status == .unauthorized {
                    Button(L.openSettings, action: openSettings)
                        .buttonStyle(.plain)
                        .font(Mono.font(12, .bold))
                        .foregroundStyle(p.bg)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 10).fill(p.ink))
                }
            }
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 30, height: 30)
                .overlay(Circle().stroke(p.ink3, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .foregroundStyle(p.ink)
        .help(help)
    }

    private func text(_ s: String, _ size: CGFloat, _ color: Color, _ weight: Font.Weight = .regular) -> Text {
        Text(s).font(Mono.font(size, weight)).foregroundColor(color)
    }

    private func batteryLabel(_ b: Double?) -> String {
        guard let b, flowOn(b) else { return "\(L.battery) · \(L.idle)" }
        return "\(L.battery) · \(b > 0 ? L.charging : L.discharging)"
    }

    private func gridLabel(_ g: Double?) -> String {
        guard let g, flowOn(g) else { return L.grid }
        return g > 0 ? L.fromGrid : L.toGrid
    }
}

func genLabel(_ s: GenSource) -> String {
    switch s {
    case .micro: L.micro
    case .generator: L.generator
    case .smartLoad: L.smartLoad
    case .none: ""
    }
}

/// Line icons from the mobile app's `assets/icons`.
func genIcon(_ s: GenSource) -> String {
    switch s {
    case .micro: "micro_inverter"
    case .generator: "generator"
    case .smartLoad: "smart_load"
    case .none: "inverter"
    }
}

func genSymbol(_ s: GenSource) -> String {
    switch s {
    case .micro: "square.grid.3x2"
    case .generator: "engine.combustion"
    case .smartLoad: "powerplug"
    case .none: "questionmark"
    }
}

/// Battery outline with its fill at the state of charge.
struct BatteryGlyph: View {
    let level: Double

    var body: some View {
        VStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 1).frame(width: 6, height: 2)
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3).stroke(lineWidth: 1.6)
                RoundedRectangle(cornerRadius: 1.5)
                    .frame(height: max(0, min(1, level)) * 15)
                    .padding(2.5)
            }
            .frame(width: 13, height: 21)
        }
        .frame(height: 24)
    }
}

/// Background dot grid, 16 pt step.
struct DotGrid: View {
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            for x in stride(from: 8.0, to: size.width, by: 16) {
                for y in stride(from: 8.0, to: size.height, by: 16) {
                    path.addEllipse(in: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5))
                }
            }
            ctx.fill(path, with: .color(color))
        }
    }
}
