import SwiftUI
import WidgetKit

struct FleetWidgetEntry: TimelineEntry {
    let date: Date
    let mode: Widget2MapMode
    let fromQuery: String
    let toQuery: String
    let recommendations: [RouteRecommendationDTO]
    let activeRecIndex: Int
    let fleet: FleetWidgetDTO?
    let mapImage: UIImage?
    let style: WidgetVisualStyle
}

struct FleetProvider: AppIntentTimelineProvider {
    typealias Entry = FleetWidgetEntry
    typealias Intent = FleetWidgetConfigIntent

    func placeholder(in context: Context) -> FleetWidgetEntry {
        let recs = RustCoreBridge.shared.recommendRoutes(from: "St. Tanjung Barat", to: "MRT Fatmawati Indomaret", priority: "balanced")?.recommendations ?? []
        return FleetWidgetEntry(
            date: Date(),
            mode: .routeMonitor,
            fromQuery: "St. Tanjung Barat",
            toQuery: "MRT Fatmawati Indomaret",
            recommendations: recs,
            activeRecIndex: 0,
            fleet: nil,
            mapImage: nil,
            style: SharedStore.widgetStyle
        )
    }

    func snapshot(for configuration: FleetWidgetConfigIntent, in context: Context) async -> FleetWidgetEntry {
        let mode = configuration.mapMode ?? SharedStore.widget2Mode
        let style = configuration.style ?? SharedStore.widgetStyle
        let fromQ = configuration.fromStop?.id ?? SharedStore.fromStation
        let toQ = configuration.toStop?.id ?? SharedStore.toStation
        let prio = configuration.priority?.rawValue ?? SharedStore.routePriorityRaw
        let recs = RustCoreBridge.shared.recommendRoutes(from: fromQ, to: toQ, priority: prio)?.recommendations ?? []
        let idx = recs.isEmpty ? 0 : SharedStore.routeAltIndex(forFrom: fromQ, to: toQ) % recs.count
        let fleet = mode == .allFleet ? RustCoreBridge.shared.fetchFleetWidget(maxVehicles: 28) : nil
        return FleetWidgetEntry(
            date: Date(),
            mode: mode,
            fromQuery: fromQ,
            toQuery: toQ,
            recommendations: recs,
            activeRecIndex: idx,
            fleet: fleet,
            mapImage: nil,
            style: style
        )
    }

    func timeline(for configuration: FleetWidgetConfigIntent, in context: Context) async -> Timeline<FleetWidgetEntry> {
        let now = Date()
        let mode = configuration.mapMode ?? SharedStore.widget2Mode
        let style = configuration.style ?? SharedStore.widgetStyle
        let fromQ = configuration.fromStop?.id ?? SharedStore.fromStation
        let toQ = configuration.toStop?.id ?? SharedStore.toStation
        let prio = configuration.priority?.rawValue ?? SharedStore.routePriorityRaw

        var recs: [RouteRecommendationDTO] = []
        var activeIdx = 0
        var fleet: FleetWidgetDTO? = nil
        var img: UIImage? = nil

        if mode == .routeMonitor {
            recs = RustCoreBridge.shared.recommendRoutes(from: fromQ, to: toQ, priority: prio)?.recommendations ?? []
            if !recs.isEmpty {
                activeIdx = SharedStore.routeAltIndex(forFrom: fromQ, to: toQ) % recs.count
                let chosen = recs[activeIdx]
                img = await WidgetMapRenderer.snapshot(
                    polyline: chosen.legs.flatMap(\.polyline),
                    vehicle: chosen.monitoredVehicle,
                    size: CGSize(width: 340, height: 185)
                )
            }
        } else {
            fleet = RustCoreBridge.shared.fetchFleetWidget(maxVehicles: 30)
            if let f = fleet {
                img = await WidgetMapRenderer.snapshotFleet(
                    vehicles: f.vehicles,
                    size: CGSize(width: 340, height: 225)
                )
            }
        }

        let next = Calendar.current.date(byAdding: .minute, value: 4, to: now) ?? now.addingTimeInterval(240)
        return Timeline(
            entries: [
                FleetWidgetEntry(
                    date: now,
                    mode: mode,
                    fromQuery: fromQ,
                    toQuery: toQ,
                    recommendations: recs,
                    activeRecIndex: activeIdx,
                    fleet: fleet,
                    mapImage: img,
                    style: style
                )
            ],
            policy: .after(next)
        )
    }
}

struct FleetWidgetView: View {
    let entry: FleetWidgetEntry

    var body: some View {
        let st = entry.style
        if entry.mode == .allFleet, let f = entry.fleet {
            fleetRadarBody(f, st: st)
                .containerBackground(st.bgGradient, for: .widget)
        } else {
            routeMonitorBody(st: st)
                .containerBackground(st.bgGradient, for: .widget)
        }
    }

    @ViewBuilder
    private func routeMonitorBody(st: WidgetVisualStyle) -> some View {
        let chosen = entry.recommendations.isEmpty ? nil : entry.recommendations[entry.activeRecIndex % entry.recommendations.count]
        VStack(alignment: .leading, spacing: 8) {
            // Top bar: Origin -> Destination + Slider (< 1/3 >) across Route Alternatives
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(entry.fromQuery) → \(entry.toQuery)")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(st.primaryText)
                        .lineLimit(1)
                    if let chosen {
                        Text("\(chosen.badge) · \(chosen.title)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.sky)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if entry.recommendations.count > 1 {
                    HStack(spacing: 4) {
                        Text("\(entry.activeRecIndex + 1)/\(entry.recommendations.count)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(st.secondaryText)
                        Button(intent: SwitchRouteAltIntent(step: -1, total: entry.recommendations.count, fromName: entry.fromQuery, toName: entry.toQuery)) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 9, weight: .bold))
                                .frame(width: 21, height: 21)
                                .background(st.cardFill)
                                .foregroundStyle(st.primaryText)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        Button(intent: SwitchRouteAltIntent(step: 1, total: entry.recommendations.count, fromName: entry.fromQuery, toName: entry.toQuery)) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .frame(width: 21, height: 21)
                                .background(Theme.sky.opacity(0.24))
                                .foregroundStyle(Theme.sky)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Live Route Map Snapshot + Monitored Vehicle Status
            ZStack(alignment: .bottomLeading) {
                if let img = entry.mapImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 165)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(st.cardFill)
                        .frame(height: 165)
                        .overlay(Text("Memuat Peta Jalur & Armada…").font(.caption).foregroundStyle(st.secondaryText))
                }

                if let chosen {
                    HStack(spacing: 5) {
                        Circle().fill(Theme.emerald).frame(width: 7, height: 7)
                        Text(chosen.monitoredVehicle.statusText)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                    .padding(7)
                }
            }

            // Scoring Trio: Waktu Tempuh | Biaya | Jarak + Skor
            if let chosen {
                HStack(spacing: 6) {
                    metricPill("WAKTU", "\(chosen.totalDurationMin) mnt", color: st.primaryText, st: st)
                    metricPill("BIAYA", Theme.formatRupiah(chosen.totalFareIdr), color: st.soonText, st: st)
                    metricPill("JARAK", String(format: "%.1f km", chosen.totalDistanceKm), color: Theme.sky, st: st)
                    metricPill("SKOR", String(format: "%.0f", chosen.overallScore), color: Theme.emerald, st: st)
                }

                if entry.recommendations.count > 1 {
                    let nextAlt = entry.recommendations[(entry.activeRecIndex + 1) % entry.recommendations.count]
                    Text("Alternatif lain: \(nextAlt.title) · \(nextAlt.totalDurationMin)m · \(Theme.formatRupiah(nextAlt.totalFareIdr)) · \(String(format: "%.1f km", nextAlt.totalDistanceKm))")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(st.secondaryText)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func metricPill(_ label: String, _ value: String, color: Color, st: WidgetVisualStyle) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(st.secondaryText)
            Text(value)
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(st.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(st.cardBorder, lineWidth: 0.6))
    }

    @ViewBuilder
    private func fleetRadarBody(_ f: FleetWidgetDTO, st: WidgetVisualStyle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if let img = entry.mapImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(st.cardFill)
                        .frame(height: 220)
                }
                HStack(spacing: 6) {
                    Circle().fill(Theme.emerald).frame(width: 7, height: 7)
                    Text("\(f.totalLive) Armada Live · \(f.updatedAtWib)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(8)
            }

            HStack(spacing: 6) {
                ForEach(f.byOperator.prefix(5)) { stat in
                    VStack(spacing: 2) {
                        Text(stat.operatorShort)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(st.secondaryText)
                        Text("\(stat.activeCount)")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color(hex: stat.accentHex))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(st.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(st.cardBorder, lineWidth: 0.6))
                }
            }
        }
    }
}

struct Widget2_MapRecommendWidget: Widget {
    let kind = "Widget2_MapRecommendWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: FleetWidgetConfigIntent.self, provider: FleetProvider()) { entry in
            FleetWidgetView(entry: entry)
        }
        .configurationDisplayName("2. Peta Monitoring & Rekomendasi Rute")
        .description("Atur titik Dari → Ke Tujuan, bandingkan Waktu/Biaya/Jarak, & pantau posisi armadanya di peta.")
        .supportedFamilies([.systemLarge])
    }
}
