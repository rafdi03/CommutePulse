import AppIntents
import WidgetKit

// MARK: - Selectable Halte / Stasiun across ALL 7,978 GTFS Stops

struct StopEntity: AppEntity, Identifiable {
    let id: String
    let subtitle: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Halte / Stasiun"
    static var defaultQuery = StopEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", subtitle: "\(subtitle)")
    }

    static let defaultTanjungBarat = StopEntity(id: "St. Tanjung Barat", subtitle: "KRL B · TJ D21 · 4B · 9H")
    static let defaultFatmawati = StopEntity(id: "MRT Fatmawati Indomaret", subtitle: "MRT NS · TJ D21 · JAK95")
}

struct StopEntityQuery: EntityStringQuery {
    static let presets: [StopEntity] = [
        StopEntity(id: "St. Tanjung Barat", subtitle: "KRL B · TJ D21 · 4B · 9H"),
        StopEntity(id: "MRT Fatmawati Indomaret", subtitle: "MRT NS · TJ D21 · JAK95"),
        StopEntity(id: "St. Bojonggede", subtitle: "KRL B Bogor Line"),
        StopEntity(id: "MRT Cipete Raya", subtitle: "MRT NS · JAK31 · JAK95"),
        StopEntity(id: "MRT Dukuh Atas BNI", subtitle: "MRT · KRL · LRT · TJ"),
        StopEntity(id: "St. Manggarai", subtitle: "KRL Bogor & Cikarang Hub"),
        StopEntity(id: "Pasar Minggu", subtitle: "KRL B · TJ · JAK95"),
        StopEntity(id: "MRT Lebak Bulus", subtitle: "MRT NS · TJ D21 · JAK95")
    ]

    func entities(for identifiers: [String]) async throws -> [StopEntity] {
        identifiers.map { id in
            Self.presets.first(where: { $0.id == id }) ?? StopEntity(id: id, subtitle: "Titik Halte Jabodetabek")
        }
    }

    func entities(matching string: String) async throws -> [StopEntity] {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return Self.presets }
        let hits = RustCoreBridge.shared.searchStations(query: trimmed)
        let mapped = hits.prefix(25).map {
            StopEntity(id: $0.name, subtitle: "\($0.operatorShort) · \($0.lines.prefix(4).joined(separator: ", "))")
        }
        return mapped.isEmpty ? Self.presets : mapped
    }

    func suggestedEntities() async throws -> [StopEntity] {
        Self.presets
    }

    func defaultResult() async -> StopEntity? {
        Self.presets.first
    }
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

// MARK: - Edit Widget Configurations (Hold Widget -> Edit Widget on iPhone)

struct StopWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Atur Halte & Gaya Widget 1"
    static var description = IntentDescription("Pilih titik halte/stasiun, lalu geser semua armada lewat halte itu langsung di widget.")

    @Parameter(title: "Titik Halte / Stasiun", default: StopEntity.defaultTanjungBarat)
    var stop: StopEntity?

    @Parameter(title: "Gaya Tampilan", default: .oled)
    var style: WidgetVisualStyle
}

struct FleetWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Atur Gaya Widget 2"
    static var description = IntentDescription("Tampilkan peta posisi seluruh armada Jabodetabek realtime.")

    @Parameter(title: "Gaya Tampilan", default: .oled)
    var style: WidgetVisualStyle
}

struct FullWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Atur Widget 3 (Full Fitur)"
    static var description = IntentDescription("Pilih halte jadwal, asal → tujuan peta rekomendasi, dan gaya widget.")

    @Parameter(title: "Halte Jadwal", default: StopEntity.defaultTanjungBarat)
    var stop: StopEntity?

    @Parameter(title: "Dari", default: StopEntity.defaultTanjungBarat)
    var fromStop: StopEntity?

    @Parameter(title: "Ke Tujuan", default: StopEntity.defaultFatmawati)
    var toStop: StopEntity?

    @Parameter(title: "Prioritas", default: .balanced)
    var priority: RoutePriorityOption

    @Parameter(title: "Gaya Tampilan", default: .oled)
    var style: WidgetVisualStyle
}

// MARK: - Interactive Home Screen Armada Switcher (< 1/4 >)

/// iOS 17+ Interactive Widget Intent: slide directly across every armada passing the selected stop.
struct SwitchModeIntent: AppIntent {
    static var title: LocalizedStringResource = "Ganti Armada di Halte"
    static var description = IntentDescription("Geser antar armada yang melewati halte pilihan langsung di Home Screen.")

    @Parameter(title: "Step")
    var step: Int

    @Parameter(title: "Total")
    var total: Int

    @Parameter(title: "Stop Name")
    var stopName: String

    init() {
        self.step = 1
        self.total = 4
        self.stopName = SharedStore.selectedStop
    }

    init(step: Int, total: Int = 4, stopName: String = SharedStore.selectedStop) {
        self.step = step
        self.total = max(1, total)
        self.stopName = stopName
    }

    func perform() async throws -> some IntentResult {
        let count = max(1, total)
        let current = SharedStore.armadaIndex(for: stopName)
        let next = (current + step + count) % count
        SharedStore.setArmadaIndex(next, for: stopName)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
