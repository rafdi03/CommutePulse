import Foundation
import CoreLocation

// MARK: - Shared App Group Storage

enum SharedStore {
    static let suiteName = "group.id.commutepulse.shared"
    static let modeIndexKey = "widget_mode_index"
    static let selectedStopKey = "widget_selected_stop"
    static let stopArmadaIndexKey = "widget_stop_armada_index"
    static let fromStationKey = "widget_from_station"
    static let toStationKey = "widget_to_station"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static var modeIndex: Int {
        get { defaults.integer(forKey: modeIndexKey) }
        set { defaults.set(newValue, forKey: modeIndexKey) }
    }

    static var selectedStop: String {
        get { defaults.string(forKey: selectedStopKey) ?? "St. Tanjung Barat" }
        set { defaults.set(newValue, forKey: selectedStopKey) }
    }

    static var stopArmadaIndex: Int {
        get { defaults.integer(forKey: stopArmadaIndexKey) }
        set { defaults.set(newValue, forKey: stopArmadaIndexKey) }
    }

    static func armadaIndex(for stopName: String) -> Int {
        let slug = stopName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "widget_stop_idx_\(slug)"
        return defaults.object(forKey: key) as? Int ?? defaults.integer(forKey: stopArmadaIndexKey)
    }

    static func setArmadaIndex(_ index: Int, for stopName: String) {
        let slug = stopName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(index, forKey: "widget_stop_idx_\(slug)")
        defaults.set(index, forKey: stopArmadaIndexKey)
    }

    static var fromStation: String {
        get { defaults.string(forKey: fromStationKey) ?? "St. Tanjung Barat" }
        set { defaults.set(newValue, forKey: fromStationKey) }
    }

    static var toStation: String {
        get { defaults.string(forKey: toStationKey) ?? "MRT Fatmawati Indomaret" }
        set { defaults.set(newValue, forKey: toStationKey) }
    }

    static var widgetStyleRaw: String {
        get { defaults.string(forKey: "widget_visual_style") ?? "oled" }
        set { defaults.set(newValue, forKey: "widget_visual_style") }
    }

    static var widgetStyle: WidgetVisualStyle {
        WidgetVisualStyle(rawValue: widgetStyleRaw) ?? .oled
    }

    static var routePriorityRaw: String {
        get { defaults.string(forKey: "widget_route_priority") ?? "balanced" }
        set { defaults.set(newValue, forKey: "widget_route_priority") }
    }

    static var widget2ModeRaw: String {
        get { defaults.string(forKey: "widget2_map_mode") ?? "route" }
        set { defaults.set(newValue, forKey: "widget2_map_mode") }
    }

    static var widget2Mode: Widget2MapMode {
        Widget2MapMode(rawValue: widget2ModeRaw) ?? .routeMonitor
    }

    static func routeAltIndex(forFrom: String, to: String) -> Int {
        let key = "widget_route_alt_\(forFrom.lowercased())_\(to.lowercased())"
        return defaults.integer(forKey: key)
    }

    static func setRouteAltIndex(_ index: Int, forFrom: String, to: String) {
        let key = "widget_route_alt_\(forFrom.lowercased())_\(to.lowercased())"
        defaults.set(max(0, index), forKey: key)
    }

    static var costStoragePath: String {
        let base = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: suiteName)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("commute_costs.json").path
    }
}

// MARK: - Codable Models (1:1 with Rust commute-core)

struct CoordinateDTO: Codable, Hashable {
    let lat: Double
    let lon: Double

    var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

struct ArrivalItemDTO: Codable, Identifiable {
    var id: String { "\(routeCode)-\(scheduledTime)" }
    let routeCode: String
    let operatorCode: String
    let destination: String
    let etaMinutes: Int
    let scheduledTime: String
    let headwayMinutes: Int
    let crowdLevel: String
    let fareIdr: Int
    let isLive: Bool

    enum CodingKeys: String, CodingKey {
        case routeCode = "route_code"
        case operatorCode = "operator"
        case destination
        case etaMinutes = "eta_minutes"
        case scheduledTime = "scheduled_time"
        case headwayMinutes = "headway_minutes"
        case crowdLevel = "crowd_level"
        case fareIdr = "fare_idr"
        case isLive = "is_live"
    }
}

struct ScheduleBoardDTO: Codable {
    let presetId: String
    let modeIndex: Int
    let totalModes: Int
    let activeLabel: String
    let operatorCode: String
    let operatorName: String
    let accentHex: String
    let lineCode: String
    let stopCode: String
    let stopName: String
    let direction: String
    let arrivals: [ArrivalItemDTO]
    let updatedAtWib: String
    let dataSource: String

    enum CodingKeys: String, CodingKey {
        case presetId = "preset_id"
        case modeIndex = "mode_index"
        case totalModes = "total_modes"
        case activeLabel = "active_label"
        case operatorCode = "operator"
        case operatorName = "operator_name"
        case accentHex = "accent_hex"
        case lineCode = "line_code"
        case stopCode = "stop_code"
        case stopName = "stop_name"
        case direction
        case arrivals
        case updatedAtWib = "updated_at_wib"
        case dataSource = "data_source"
    }
}

struct VehiclePositionDTO: Codable {
    let routeCode: String
    let operatorCode: String
    let accentHex: String
    let currentCoord: CoordinateDTO
    let nextStopName: String
    let etaNextStopMin: Int
    let progressRatio: Double
    let statusText: String

    enum CodingKeys: String, CodingKey {
        case routeCode = "route_code"
        case operatorCode = "operator"
        case accentHex = "accent_hex"
        case currentCoord = "current_coord"
        case nextStopName = "next_stop_name"
        case etaNextStopMin = "eta_next_stop_min"
        case progressRatio = "progress_ratio"
        case statusText = "status_text"
    }
}

struct RouteLegDTO: Codable, Identifiable {
    var id: String { "\(lineCode)-\(fromStop)-\(toStop)" }
    let operatorCode: String
    let operatorName: String
    let accentHex: String
    let lineCode: String
    let lineName: String
    let fromStop: String
    let toStop: String
    let durationMin: Int
    let waitMin: Int
    let fareIdr: Int
    let distanceKm: Double
    let polyline: [CoordinateDTO]

    enum CodingKeys: String, CodingKey {
        case operatorCode = "operator"
        case operatorName = "operator_name"
        case accentHex = "accent_hex"
        case lineCode = "line_code"
        case lineName = "line_name"
        case fromStop = "from_stop"
        case toStop = "to_stop"
        case durationMin = "duration_min"
        case waitMin = "wait_min"
        case fareIdr = "fare_idr"
        case distanceKm = "distance_km"
        case polyline
    }
}

struct RouteRecommendationDTO: Codable, Identifiable {
    let id: String
    let title: String
    let badge: String
    let summary: String
    let totalDurationMin: Int
    let totalFareIdr: Int
    let totalDistanceKm: Double
    let overallScore: Double
    let timeScore: Double
    let costScore: Double
    let distanceScore: Double
    let legs: [RouteLegDTO]
    let monitoredVehicle: VehiclePositionDTO

    enum CodingKeys: String, CodingKey {
        case id, title, badge, summary
        case totalDurationMin = "total_duration_min"
        case totalFareIdr = "total_fare_idr"
        case totalDistanceKm = "total_distance_km"
        case overallScore = "overall_score"
        case timeScore = "time_score"
        case costScore = "cost_score"
        case distanceScore = "distance_score"
        case legs
        case monitoredVehicle = "monitored_vehicle"
    }
}

struct RouteQueryResultDTO: Codable {
    let fromQuery: String
    let toQuery: String
    let priority: String
    let recommendations: [RouteRecommendationDTO]
    let updatedAtWib: String

    enum CodingKeys: String, CodingKey {
        case fromQuery = "from_query"
        case toQuery = "to_query"
        case priority
        case recommendations
        case updatedAtWib = "updated_at_wib"
    }
}

struct CostEntryDTO: Codable, Identifiable {
    let id: String
    let timestampWib: String
    let dateYmd: String
    let fromName: String
    let toName: String
    let operators: [String]
    let routeSummary: String
    let fareIdr: Int
    let durationMin: Int
    let distanceKm: Double

    enum CodingKeys: String, CodingKey {
        case id
        case timestampWib = "timestamp_wib"
        case dateYmd = "date_ymd"
        case fromName = "from_name"
        case toName = "to_name"
        case operators
        case routeSummary = "route_summary"
        case fareIdr = "fare_idr"
        case durationMin = "duration_min"
        case distanceKm = "distance_km"
    }
}

struct OperatorCostBreakdownDTO: Codable, Identifiable {
    var id: String { operatorCode }
    let operatorCode: String
    let operatorName: String
    let accentHex: String
    let totalIdr: Int
    let tripCount: Int

    enum CodingKeys: String, CodingKey {
        case operatorCode = "operator"
        case operatorName = "operator_name"
        case accentHex = "accent_hex"
        case totalIdr = "total_idr"
        case tripCount = "trip_count"
    }
}

struct CostSummaryDTO: Codable {
    let todayIdr: Int
    let thisWeekIdr: Int
    let thisMonthIdr: Int
    let totalTrips: Int
    let byOperator: [OperatorCostBreakdownDTO]
    let recentEntries: [CostEntryDTO]

    enum CodingKeys: String, CodingKey {
        case todayIdr = "today_idr"
        case thisWeekIdr = "this_week_idr"
        case thisMonthIdr = "this_month_idr"
        case totalTrips = "total_trips"
        case byOperator = "by_operator"
        case recentEntries = "recent_entries"
    }
}

struct FleetModeStatDTO: Codable, Identifiable {
    var id: String { operatorShort }
    let operatorShort: String
    let operatorName: String
    let accentHex: String
    let activeCount: Int
    let sampleStatus: String

    enum CodingKeys: String, CodingKey {
        case operatorShort = "operator_short"
        case operatorName = "operator_name"
        case accentHex = "accent_hex"
        case activeCount = "active_count"
        case sampleStatus = "sample_status"
    }
}

struct FleetWidgetDTO: Codable {
    let totalLive: Int
    let byOperator: [FleetModeStatDTO]
    let vehicles: [VehiclePositionDTO]
    let updatedAtWib: String

    enum CodingKeys: String, CodingKey {
        case totalLive = "total_live"
        case byOperator = "by_operator"
        case vehicles
        case updatedAtWib = "updated_at_wib"
    }
}

struct StationDTO: Codable, Identifiable {
    var id: String { "\(operatorCode)-\(code)-\(name)" }
    let code: String
    let name: String
    let operatorCode: String
    let operatorShort: String
    let accentHex: String
    let lines: [String]

    enum CodingKeys: String, CodingKey {
        case code, name, lines
        case operatorCode = "operator"
        case operatorShort = "operator_short"
        case accentHex = "accent_hex"
    }
}

struct CombinedWidgetDTO: Codable {
    let schedule: ScheduleBoardDTO
    let topRoute: RouteRecommendationDTO?
    let alternatives: [RouteRecommendationDTO]
    let todaySpendIdr: Int
    let updatedAtWib: String

    enum CodingKeys: String, CodingKey {
        case schedule
        case topRoute = "top_route"
        case alternatives
        case todaySpendIdr = "today_spend_idr"
        case updatedAtWib = "updated_at_wib"
    }
}

// MARK: - Rust FFI Wrapper

final class RustCoreBridge {
    static let shared = RustCoreBridge()
    private let decoder = JSONDecoder()

    private func decode<T: Decodable>(_ ptr: UnsafeMutablePointer<CChar>?) -> T? {
        guard let ptr else { return nil }
        defer { commute_free_string(ptr) }
        let jsonString = String(cString: ptr)
        guard let data = jsonString.data(using: .utf8) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    func fetchSchedule(modeIndex: Int) -> ScheduleBoardDTO? {
        decode(commute_get_schedule_json(modeIndex))
    }

    func fetchStopSchedule(stop: String, armadaIndex: Int) -> ScheduleBoardDTO? {
        decode(commute_get_stop_schedule_json(stop, armadaIndex))
    }

    func fetchFleetWidget(maxVehicles: Int = 28) -> FleetWidgetDTO? {
        decode(commute_get_fleet_widget_json(maxVehicles))
    }

    func searchStations(query: String) -> [StationDTO] {
        decode(commute_search_stations_json(query)) ?? []
    }

    func recommendRoutes(from: String, to: String, priority: String = "balanced") -> RouteQueryResultDTO? {
        decode(commute_recommend_routes_json(from, to, priority))
    }

    func fetchCombined(modeIndex: Int, from: String, to: String) -> CombinedWidgetDTO? {
        decode(commute_get_combined_json(modeIndex, from, to, SharedStore.costStoragePath))
    }

    @discardableResult
    func recordCost(
        from: String,
        to: String,
        operatorCode: String,
        summary: String,
        fareIdr: Int,
        durationMin: Int,
        distanceKm: Double
    ) -> CostEntryDTO? {
        decode(commute_record_cost_json(
            SharedStore.costStoragePath,
            from,
            to,
            operatorCode,
            summary,
            UInt32(max(0, fareIdr)),
            UInt32(max(0, durationMin)),
            distanceKm
        ))
    }

    func fetchCostSummary() -> CostSummaryDTO? {
        decode(commute_get_cost_summary_json(SharedStore.costStoragePath))
    }
}
