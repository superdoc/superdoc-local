import AppKit
import SwiftUI

enum LocalAppearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: "Use System Setting"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum LocalAccent: String, CaseIterable {
    case neutral, pine

    var title: String { self == .neutral ? "Warm Neutral" : "Pine" }
}

@MainActor struct LocalPalette {
    private static let values: [String: Any] = {
        guard let url = Bundle.main.url(forResource: "palettes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let palette = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return palette
    }()

    private let colors: [String: Any]
    private let accent: [String: String]

    init(_ scheme: ColorScheme, _ selection: LocalAccent) {
        colors = Self.values[scheme == .dark ? "dark" : "light"] as? [String: Any] ?? [:]
        accent = colors[selection.rawValue] as? [String: String] ?? [:]
    }

    var chrome: Color { color("chrome", fallback: .windowBackgroundColor) }
    var ink: Color { color("ink", fallback: .labelColor) }
    var muted: Color { color("muted", fallback: .secondaryLabelColor) }
    var line: Color { color("line", fallback: .separatorColor) }
    var warning: Color { color("warning", fallback: .windowBackgroundColor) }
    var warningInk: Color { color("warningInk", fallback: .labelColor) }
    var primary: Color { color("accent", fallback: .controlAccentColor) }
    var onPrimary: Color { color("onAccent", fallback: .alternateSelectedControlTextColor) }

    private func color(_ key: String, fallback: NSColor) -> Color {
        guard let hex = accent[key] ?? colors[key] as? String,
              let rgb = UInt32(hex.dropFirst(), radix: 16) else { return Color(nsColor: fallback) }
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}
