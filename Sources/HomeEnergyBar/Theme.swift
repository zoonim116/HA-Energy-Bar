import AppKit
import SwiftUI

/// Monochrome «phosphor» palette from the mobile app: every tone is the
/// phosphor RGB × t.
struct Palette {
    let ink, ink2, ink3, ink4, card, bg: Color

    init(_ p: Phosphor) {
        let (r, g, b): (Double, Double, Double) = switch p {
        case .green: (0x5C, 0xFF, 0x8A)
        case .amber: (0xFF, 0xB2, 0x38)
        case .ice: (0xBF, 0xE6, 0xFF)
        }
        func tone(_ t: Double) -> Color { Color(red: r * t / 255, green: g * t / 255, blue: b * t / 255) }
        ink = tone(1)
        ink2 = tone(0.80)
        ink3 = tone(0.38)
        ink4 = tone(0.16)
        card = tone(0.06)
        bg = tone(0.025)
    }
}

/// JetBrains Mono (bundled, registered by `ATSApplicationFontsPath`), system
/// monospaced as a fallback when run outside the .app.
enum Mono {
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name = switch weight {
        case .bold, .semibold, .heavy: "JetBrainsMono-Bold"
        case .medium: "JetBrainsMono-Medium"
        default: "JetBrainsMono-Regular"
        }
        if NSFont(name: name, size: size) != nil { return .custom(name, size: size) }
        return .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Line icons from the design package (SVG, `currentColor` → template), with
/// an SF Symbol fallback.
struct LineIcon: View {
    let name: String
    let fallback: String
    var size: CGFloat = 26

    private static var cache: [String: NSImage] = [:]

    var body: some View {
        if let image = Self.load(name) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(height: size)
        } else {
            Image(systemName: fallback).font(.system(size: size * 0.75, weight: .light))
        }
    }

    private static func load(_ name: String) -> NSImage? {
        if let hit = cache[name] { return hit }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Icons")
                ?? URL(fileURLWithPath: "Resources/Icons/\(name).svg") as URL?,
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        cache[name] = image
        return image
    }
}

/// Power numbers: kW with two decimals (`6.42`) or whole watts (`6420`).
struct PowerFormat {
    var watts: Bool

    var unit: String { watts ? L.W : L.kW }

    func value(_ kw: Double?, digits: Int = 2) -> String {
        guard let kw else { return "—" }
        return watts ? "\(Int((abs(kw) * 1000).rounded()))" : String(format: "%.\(digits)f", abs(kw))
    }

    /// `1.20` positive, `−2.40` negative (U+2212); no `+`, no sign below 10 W.
    func signed(_ kw: Double?) -> String {
        guard let kw else { return "—" }
        let sign = kw <= -0.01 ? "−" : ""
        return sign + value(kw)
    }
}

func kwh(_ v: Double?) -> String {
    guard let v else { return "—" }
    return String(format: v >= 100 ? "%.0f" : "%.1f", v)
}
