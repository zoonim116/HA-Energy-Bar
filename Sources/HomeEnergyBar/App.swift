import AppKit
import HomeEnergyCore
import SwiftUI

@main
enum HomeEnergyBarApp {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-preview"), i + 1 < args.count {
            renderPreview(to: args[i + 1])
            return
        }
        if args.contains("--diagnose") {
            diagnose()
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// Connects with the saved settings and prints the detected sensors and
/// values (`HomeEnergyBar --diagnose`).
@MainActor
private func diagnose() {
    let settings = SettingsStore()
    let store = EnergyStore(settings: settings)
    guard settings.connection != nil else {
        print("Not configured: set the Home Assistant URL and token in Settings.")
        return
    }
    store.restart()
    let deadline = Date().addingTimeInterval(25)
    while Date() < deadline, store.status != .unauthorized,
          store.snapshot == nil || store.totals == nil {
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
    print("status: \(store.status)  error: \(store.lastError ?? "-")")
    for role in Role.allCases { print("  \(role.rawValue): \(store.roles[role] ?? "—")") }
    if let s = store.snapshot {
        print("pv \(s.pv ?? .nan) (pv1 \(s.pv1 ?? .nan), pv2 \(s.pv2 ?? .nan))  load \(s.house ?? .nan)  "
            + "battery \(s.battery ?? .nan) soc \(s.soc ?? .nan)  grid \(s.grid ?? .nan)  "
            + "gen[\(s.genSource)] \(s.gen ?? .nan)  car \(s.hasCar ? "\(s.car ?? .nan)" : "none")  "
            + "temp \(s.inverterTemp ?? .nan)  forecast \(s.forecastRemaining ?? .nan)")
    }
    if let t = store.totals { print("today: \(t)") }
}

/// Renders screenshots with demo data to PNGs (`--render-preview <dir>`, run
/// from the repo root so the bundled fonts are found).
@MainActor
private func renderPreview(to dir: String) {
    _ = NSApplication.shared
    for font in ["Regular", "Medium", "Bold"] {
        let url = URL(fileURLWithPath: "Resources/Fonts/JetBrainsMono-\(font).ttf")
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
    func save(_ rep: NSBitmapImageRep?, _ name: String) {
        guard let png = rep?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        print("wrote \(name)")
    }
    func bitmap(_ image: NSImage?) -> NSBitmapImageRep? {
        image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
    }

    let settings = SettingsStore()
    let scenes: [(EnergyStore.DemoScene, Phosphor)] = [(.day, .green), (.evening, .amber), (.night, .ice)]
    for (scene, phosphor) in scenes {
        let store = EnergyStore(settings: settings)
        store.loadDemo(scene)
        let renderer = ImageRenderer(content: DashboardView(
            store: store, settings: settings, openSettings: {}, quit: {}, phosphor: phosphor))
        renderer.scale = 2
        save(bitmap(renderer.nsImage), "popover-\(scene.rawValue).png")
    }

    // Menu bar item on a light and a dark bar, @2x.
    let title = StatusBarImage.render(
        [("sun.max", "6.42"), ("house", "3.08"), ("battery.75percent", "78%↓"), ("bolt", "−0.34")],
        showIcons: true, dim: false)
    for (name, bar, ink) in [("light", NSColor(white: 0.93, alpha: 1), NSColor.black),
                             ("dark", NSColor(white: 0.14, alpha: 1), NSColor.white)] {
        let size = NSSize(width: title.size.width + 28, height: 24)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        bar.setFill()
        NSRect(origin: .zero, size: size).fill()
        let tinted = NSImage(size: title.size, flipped: false) { r in
            title.draw(in: r)
            ink.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(at: NSPoint(x: 14, y: (size.height - title.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        save(rep, "menubar-\(name).png")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SettingsStore()
    private lazy var store = EnergyStore(settings: settings)
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let host = NSHostingController(rootView: DashboardView(
            store: store, settings: settings,
            openSettings: { [weak self] in self?.showSettings() },
            quit: { NSApp.terminate(nil) }
        ))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)

        store.onUpdate = { [weak self] in self?.updateTitle() }
        observeSettings()
        updateTitle()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.store.restart() } }

        store.restart()
        if settings.connection == nil { showSettings() }
    }

    /// Re-renders the title when menu bar options change.
    private func observeSettings() {
        withObservationTracking {
            _ = (settings.menuItems, settings.showIcons, settings.useWatts)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateTitle()
                self?.observeSettings()
            }
        }
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: L.refresh, action: #selector(refresh), keyEquivalent: "r").target = self
            menu.addItem(withTitle: L.settings, action: #selector(showSettings), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: L.quit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func refresh() { store.restart() }

    @objc func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: SettingsView(settings: settings, store: store)
            ))
            window.title = L.settingsTitle
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: menu bar title

    private func updateTitle() {
        guard let button = statusItem?.button else { return }
        let items = titleItems()
        button.image = StatusBarImage.render(items, showIcons: settings.showIcons, dim: store.status != .online)
        button.imagePosition = .imageOnly
        button.toolTip = "HA Energy Bar — \(store.status)"
    }

    private func titleItems() -> [(symbol: String, text: String)] {
        guard let s = store.snapshot else { return [("bolt.circle", store.status == .notConfigured ? "" : "—")] }
        let f = PowerFormat(watts: settings.useWatts)
        var out: [(String, String)] = []
        for item in settings.menuItems {
            switch item {
            case .pv:
                let night = s.sun.map { !$0.isUp } ?? false
                out.append((night && !flowOn(s.pv ?? 0) ? "moon" : "sun.max", f.value(s.pv)))
            case .pvTotal:
                // Inverter PV + what the GEN port feeds in (microinverter / generator, not SmartLoad).
                let extra = s.genSource == .micro || s.genSource == .generator ? max(s.gen ?? 0, 0) : 0
                let sun: Double = s.pv ?? 0
                let total: Double? = s.pv == nil && extra == 0 ? nil : sun + extra
                out.append(("sun.max.fill", f.value(total)))
            case .load:
                out.append(("house", f.value(s.house)))
            case .battery:
                let soc = s.soc ?? 0
                let level = soc >= 88 ? 100 : soc >= 63 ? 75 : soc >= 38 ? 50 : soc >= 13 ? 25 : 0
                // Icon keeps the real level; ↓ charging (into the battery), ↑ discharging, nothing when idle (< 10 W).
                let b = s.battery ?? 0
                let arrow = !flowOn(b) ? "" : (b > 0 ? "↓" : "↑")
                out.append(("battery.\(level)percent", (s.soc.map { "\(Int($0.rounded()))%" } ?? "—") + arrow))
            case .batteryPower:
                out.append(("minus.plus.batteryblock", f.signed(s.battery.map { -$0 }) /* shown + discharging, − charging */))
            case .grid:
                // + import, − export (as in the mobile app).
                out.append(("bolt", f.signed(s.grid)))
            case .gen:
                if s.genSource != .none { out.append((genSymbol(s.genSource), f.value(s.gen))) }
            case .car:
                if s.hasCar { out.append(("car", f.value(s.car))) }
            case .temp:
                if let t = s.inverterTemp { out.append(("thermometer.medium", "\(Int(t.rounded()))°")) }
            }
        }
        return out.isEmpty ? [("bolt.circle", "")] : out
    }
}

/// The menu bar title as one template image (adapts to light/dark menu bars).
enum StatusBarImage {
    static func render(_ items: [(symbol: String, text: String)], showIcons: Bool, dim: Bool) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let s = NSMutableAttributedString()
        for (i, item) in items.enumerated() {
            if i > 0 { s.append(NSAttributedString(string: "  ", attributes: attrs)) }
            let iconOnly = item.text.isEmpty
            if showIcons || iconOnly,
               let img = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)?
                   .withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) {
                let a = NSTextAttachment()
                a.image = img
                a.bounds = CGRect(x: 0, y: (font.capHeight - img.size.height) / 2,
                                  width: img.size.width, height: img.size.height)
                s.append(NSAttributedString(attachment: a))
                if !iconOnly { s.append(NSAttributedString(string: "\u{2009}", attributes: attrs)) }
            }
            s.append(NSAttributedString(string: item.text, attributes: attrs))
        }
        let size = s.size()
        let height = NSStatusBar.system.thickness
        let image = NSImage(size: NSSize(width: ceil(size.width) + 2, height: height), flipped: false) { rect in
            if dim { NSGraphicsContext.current?.cgContext.setAlpha(0.45) }
            s.draw(at: NSPoint(x: 1, y: ((rect.height - size.height) / 2).rounded()))
            return true
        }
        image.isTemplate = true
        return image
    }
}
