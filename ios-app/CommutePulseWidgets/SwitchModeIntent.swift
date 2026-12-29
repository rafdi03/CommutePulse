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
        nil
    }
}

// MARK: - Edit Widget Configurations (Optional nil = otomatis ikuti pilihan di Layar Awal Aplikasi!)

struct StopWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Atur Halte & Gaya Widget 1"
    static var description = IntentDescription("Kosongkan untuk otomatis mengikuti Halte & Gaya yang Anda pilih di aplikasi.")

    @Parameter(title: "Titik Halte / Stasiun")
    var stop: StopEntity?

    @Parameter(title: "Gaya Tampilan")
    var style: WidgetVisualStyle?
}

struct FleetWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Atur Peta & Rute Widget 2"
    static var description = IntentDescription("Pilih Dari → Ke Tujuan untuk pantau rute & posisi armada, atau mode Radar Semua Armada.")

    @Parameter(title: "Mode Peta")
    var mapMode: Widget2MapMode?

    @Parameter(title: "Dari (Titik Awal)")
    var fromStop: StopEntity?

    @Parameter(title: "Ke Tujuan")
    var toStop: StopEntity?

    @Parameter(title: "Prioritas")
    var priority: RoutePriorityOption?

    @Parameter(title: "Gaya Tampilan")
    var style: WidgetVisualStyle?
}

struct FullWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Atur Widget 3 (Kombinasi)"
    static var description = IntentDescription("Kosongkan untuk otomatis mengikuti settingan dari aplikasi CommutePulse.")

    @Parameter(title: "Halte Jadwal")
    var stop: StopEntity?

    @Parameter(title: "Dari (Titik Awal)")
    var fromStop: StopEntity?

    @Parameter(title: "Ke Tujuan")
    var toStop: StopEntity?

    @Parameter(title: "Prioritas")
    var priority: RoutePriorityOption?

    @Parameter(title: "Gaya Tampilan")
    var style: WidgetVisualStyle?
}

// MARK: - Interactive Home Screen Widget Sliders

/// Geser antar semua armada yang melewati halte pilihan langsung di Widget 1 & Widget 3.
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

/// Geser antar alternatif rekomendasi rute (misal D21 <-> JAK95 <-> KRL+MRT) langsung di Widget 2 & Widget 3.
struct SwitchRouteAltIntent: AppIntent {
    static var title: LocalizedStringResource = "Ganti Alternatif Rute"
    static var description = IntentDescription("Bandingkan & pantau armada alternatif rekomendasi rute langsung di Home Screen.")

    @Parameter(title: "Step")
    var step: Int

    @Parameter(title: "Total")
    var total: Int

    @Parameter(title: "From Name")
    var fromName: String

    @Parameter(title: "To Name")
    var toName: String

    init() {
        self.step = 1
        self.total = 3
        self.fromName = SharedStore.fromStation
        self.toName = SharedStore.toStation
    }

    init(step: Int, total: Int = 3, fromName: String = SharedStore.fromStation, toName: String = SharedStore.toStation) {
        self.step = step
        self.total = max(1, total)
        self.fromName = fromName
        self.toName = toName
    }

    func perform() async throws -> some IntentResult {
        let count = max(1, total)
        let current = SharedStore.routeAltIndex(forFrom: fromName, to: toName)
        let next = (current + step + count) % count
        SharedStore.setRouteAltIndex(next, forFrom: fromName, to: toName)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
