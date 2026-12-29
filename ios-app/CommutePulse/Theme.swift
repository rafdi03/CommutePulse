import AppIntents
import SwiftUI

enum WidgetVisualStyle: String, CaseIterable, Codable, AppEnum {
    case oled = "oled"
    case cream = "cream"
    case forest = "forest"
    case glass = "glass"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Gaya Widget"
    static var caseDisplayRepresentations: [WidgetVisualStyle: DisplayRepresentation] = [
        .oled: "OLED Dark 2026",
        .cream: "Krem Minimal (iWidget)",
        .forest: "Hutan Matte",
        .glass: "Kaca Frosted Terang"
    ]

    var label: String {
        switch self {
        case .oled: return "OLED"
        case .cream: return "Krem"
        case .forest: return "Hutan"
        case .glass: return "Frosted"
        }
    }

    var bgGradient: LinearGradient {
        switch self {
        case .oled:
            return LinearGradient(colors: [Color(hex: "#060A14"), Color(hex: "#0C1426")], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .cream:
            return LinearGradient(colors: [Color(hex: "#FDFAE6"), Color(hex: "#F9F3D2")], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .forest:
            return LinearGradient(colors: [Color(hex: "#2D372C"), Color(hex: "#212B22")], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .glass:
            return LinearGradient(colors: [Color(hex: "#F1F5F9"), Color(hex: "#E2E8F0")], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    var cardFill: Color {
        switch self {
        case .oled: return Color(hex: "#131D34")
        case .cream: return Color.white.opacity(0.92)
        case .forest: return Color.white.opacity(0.09)
        case .glass: return Color.white.opacity(0.72)
        }
    }

    var cardBorder: Color {
        switch self {
        case .oled: return Color.white.opacity(0.11)
        case .cream: return Color(hex: "#C25E28").opacity(0.42)
        case .forest: return Color.white.opacity(0.15)
        case .glass: return Color.white.opacity(0.85)
        }
    }

    var primaryText: Color {
        switch self {
        case .oled, .forest: return .white
        case .cream, .glass: return Color(hex: "#0F172A")
        }
    }

    var secondaryText: Color {
        switch self {
        case .oled: return Color(hex: "#94A3B8")
        case .forest: return Color(hex: "#CBD5E1")
        case .cream, .glass: return Color(hex: "#475569")
        }
    }

    var soonFill: Color {
        switch self {
        case .oled, .forest: return Color(hex: "#10B981").opacity(0.14)
        case .cream, .glass: return Color(hex: "#DCFCE7")
        }
    }

    var soonText: Color {
        switch self {
        case .oled, .forest: return Color(hex: "#34D399")
        case .cream, .glass: return Color(hex: "#15803D")
        }
    }
}

enum Widget2MapMode: String, CaseIterable, Codable, AppEnum {
    case routeMonitor = "route"
    case allFleet = "fleet"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Mode Widget 2"
    static var caseDisplayRepresentations: [Widget2MapMode: DisplayRepresentation] = [
        .routeMonitor: "Peta & Rekomendasi Rute (Dari → Ke)",
        .allFleet: "Radar Seluruh Armada Jakarta"
    ]
}

enum RoutePriorityOption: String, CaseIterable, Codable, AppEnum {
    case balanced = "balanced"
    case fastest = "fastest"
    case cheapest = "cheapest"
    case shortest = "shortest"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Prioritas Rute"
    static var caseDisplayRepresentations: [RoutePriorityOption: DisplayRepresentation] = [
        .balanced: "Seimbang (Waktu/Biaya/Jarak)",
        .fastest: "Waktu Tercepat",
        .cheapest: "Biaya Termurah",
        .shortest: "Jarak Terdekat"
    ]
}

enum Theme {
    // 2026 OLED-optimized dark glass palette for iPhone 11 Pro Super Retina XDR
    static let surface = Color(hex: "#060A14")
    static let surfaceBottom = Color(hex: "#0C1426")
    static let card = Color(hex: "#131D34")
    static let subtleCard = Color(hex: "#0F172A")
    static let hairline = Color.white.opacity(0.11)
    static let textPrimary = Color.white
    static let textSecondary = Color(hex: "#94A3B8")
    static let emerald = Color(hex: "#10B981")
    static let sky = Color(hex: "#38BDF8")

    static var oledGradient: LinearGradient {
        LinearGradient(
            colors: [surface, surfaceBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private static let rupiahFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        return formatter
    }()

    static func formatRupiah(_ amount: Int) -> String {
        if amount == 0 { return "Gratis" }
        let num = rupiahFormatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
        return "Rp \(num)"
    }

    static func formatSpend(_ amount: Int) -> String {
        let num = rupiahFormatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
        return "Rp \(num)"
    }
}

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}
