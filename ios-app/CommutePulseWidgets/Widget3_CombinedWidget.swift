import SwiftUI
import WidgetKit

struct CombinedEntry: TimelineEntry {
    let date: Date
    let board: ScheduleBoardDTO
    let recommendations: [RouteRecommendationDTO]
    let activeRecIndex: Int
    let todaySpendIdr: Int
    let mapImage: UIImage?
    let stopQuery: String
    let fromQuery: String
    let toQuery: String
    let style: WidgetVisualStyle
}

struct CombinedProvider: AppIntentTimelineProvider {
    typealias Entry = CombinedEntry
    typealias Intent = FullWidgetConfigIntent

    func placeholder(in context: Context) -> CombinedEntry {
        let b = RustCoreBridge.shared.fetchStopSchedule(stop: "St. Tanjung Barat", armadaIndex: 0)!
        let recs = RustCoreBridge.shared.recommendRoutes(from: "St. Tanjung Barat", to: "MRT Fatmawati Indomaret", priority: "balanced")?.recommendations ?? []
        return CombinedEntry(
            date: Date(),
            board: b,
            recommendations: recs,
            activeRecIndex: 0,
            todaySpendIdr: 0,
            mapImage: nil,
            stopQuery: "St. Tanjung Barat",
            fromQuery: "St. Tanjung Barat",
            toQuery: "MRT Fatmawati Indomaret",
            style: SharedStore.widgetStyle
        )
    }

    func snapshot(for configuration: FullWidgetConfigIntent, in context: Context) async -> CombinedEntry {
        let stopQ = configuration.stop?.id ?? SharedStore.selectedStop
        let fromQ = configuration.fromStop?.id ?? SharedStore.fromStation
        let toQ = configuration.toStop?.id ?? SharedStore.toStation
        let prio = configuration.priority?.rawValue ?? SharedStore.routePriorityRaw
        let style = configuration.style ?? SharedStore.widgetStyle
        let idx = SharedStore.armadaIndex(for: stopQ)

        let b = RustCoreBridge.shared.fetchStopSchedule(stop: stopQ, armadaIndex: idx)!
        let recs = RustCoreBridge.shared.recommendRoutes(from: fromQ, to: toQ, priority: prio)?.recommendations ?? []
        let altIdx = recs.isEmpty ? 0 : SharedStore.routeAltIndex(forFrom: fromQ, to: toQ) % recs.count
        let spend = RustCoreBridge.shared.fetchCostSummary()?.todayIdr ?? 0
        return CombinedEntry(
            date: Date(),
            board: b,
            recommendations: recs,
            activeRecIndex: altIdx,
            todaySpendIdr: spend,
            mapImage: nil,
            stopQuery: stopQ,
            fromQuery: fromQ,
            toQuery: toQ,
            style: style
        )
    }

    func timeline(for configuration: FullWidgetConfigIntent, in context: Context) async -> Timeline<CombinedEntry> {
        let now = Date()
        let stopQ = configuration.stop?.id ?? SharedStore.selectedStop
        let fromQ = configuration.fromStop?.id ?? SharedStore.fromStation
        let toQ = configuration.toStop?.id ?? SharedStore.toStation
        let prio = configuration.priority?.rawValue ?? SharedStore.routePriorityRaw
        let style = configuration.style ?? SharedStore.widgetStyle
        let idx = SharedStore.armadaIndex(for: stopQ)

        let base = RustCoreBridge.shared.fetchStopSchedule(stop: stopQ, armadaIndex: idx)!
        async let enrichedTask = CommuteApiLive.shared.enrichScheduleBoard(base)

        let recs = RustCoreBridge.shared.recommendRoutes(from: fromQ, to: toQ, priority: prio)?.recommendations ?? []
        let altIdx = recs.isEmpty ? 0 : SharedStore.routeAltIndex(forFrom: fromQ, to: toQ) % recs.count
        let spend = RustCoreBridge.shared.fetchCostSummary()?.todayIdr ?? 0

        var img: UIImage? = nil
        if !recs.isEmpty {
            let chosen = recs[altIdx]
            img = await WidgetMapRenderer.snapshot(
                polyline: chosen.legs.flatMap(\.polyline),
                vehicle: chosen.monitoredVehicle,
                size: CGSize(width: 340, height: 108)
            )
        }
        let b = await enrichedTask
        let next = Calendar.current.date(byAdding: .minute, value: 4, to: now) ?? now.addingTimeInterval(240)
        return Timeline(
            entries: [
                CombinedEntry(
                    date: now,
                    board: b,
                    recommendations: recs,
                    activeRecIndex: altIdx,
                    todaySpendIdr: spend,
                    mapImage: img,
                    stopQuery: stopQ,
                    fromQuery: fromQ,
                    toQuery: toQ,
                    style: style
                )
            ],
            policy: .after(next)
        )
    }
}

struct CombinedWidgetView: View {
    let entry: CombinedEntry

    var body: some View {
        let s = entry.board
        let st = entry.style
        let chosen = entry.recommendations.isEmpty ? nil : entry.recommendations[entry.activeRecIndex % entry.recommendations.count]

        VStack(alignment: .leading, spacing: 7) {
            // 1. Top Strip: Halte + Slider (< 1/N >) across ALL armada at stop
            HStack(spacing: 6) {
                Text(s.lineCode)
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: s.accentHex))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                Text(s.stopName)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(st.primaryText)
                    .lineLimit(1)

                Spacer()

                Text("\(s.modeIndex + 1)/\(max(1, s.totalModes))")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(st.secondaryText)

                Button(intent: SwitchModeIntent(step: -1, total: s.totalModes, stopName: entry.stopQuery)) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(st.cardFill)
                        .foregroundStyle(st.primaryText)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Button(intent: SwitchModeIntent(step: 1, total: s.totalModes, stopName: entry.stopQuery)) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Theme.sky.opacity(0.24))
                        .foregroundStyle(Theme.sky)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(s.arrivals.prefix(3)) { item in
                    HStack(spacing: 4) {
                        Text("\(item.etaMinutes)m")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(item.etaMinutes <= 5 ? st.soonText : st.primaryText)
                        Text(item.scheduledTime)
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(st.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5.5)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(item.etaMinutes <= 5 ? st.soonFill : st.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(st.cardBorder, lineWidth: 0.6))
                }
            }

            // 2. Middle: Live GTFS Route Map Snapshot
            ZStack(alignment: .bottomLeading) {
                if let img = entry.mapImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 108)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(st.cardFill)
                        .frame(height: 108)
                }

                if let chosen {
                    HStack(spacing: 5) {
                        Circle().fill(Theme.emerald).frame(width: 6, height: 6)
                        Text(chosen.monitoredVehicle.statusText)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(6)
                }
            }

            // 3. Bottom: Route Alternative Switcher (< 1/3 >) + Metrics + Today Spend
            if let chosen {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(chosen.title)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(st.primaryText)
                            .lineLimit(1)
                        Spacer()
                        if entry.recommendations.count > 1 {
                            Button(intent: SwitchRouteAltIntent(step: -1, total: entry.recommendations.count, fromName: entry.fromQuery, toName: entry.toQuery)) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .frame(width: 18, height: 18)
                                    .background(Color.white.opacity(0.08))
                                    .foregroundStyle(st.primaryText)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            Button(intent: SwitchRouteAltIntent(step: 1, total: entry.recommendations.count, fromName: entry.fromQuery, toName: entry.toQuery)) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .frame(width: 18, height: 18)
                                    .background(Theme.sky.opacity(0.24))
                                    .foregroundStyle(Theme.sky)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        Text("Hari ini \(Theme.formatSpend(entry.todaySpendIdr))")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(st.soonFill)
                            .foregroundStyle(st.soonText)
                            .clipShape(Capsule())
                    }
                    HStack(spacing: 8) {
                        Text("\(chosen.totalDurationMin) mnt")
                        Text("·")
                        Text(Theme.formatRupiah(chosen.totalFareIdr))
                            .foregroundStyle(Theme.sky)
                        Text("·")
                        Text("\(String(format: "%.1f", chosen.totalDistanceKm)) km")
                        Spacer()
                        Text("\(chosen.badge) \(entry.activeRecIndex + 1)/\(max(1, entry.recommendations.count))")
                            .foregroundStyle(Theme.emerald)
                    }
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(st.secondaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(st.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(st.cardBorder, lineWidth: 0.6))
            }
        }
        .containerBackground(st.bgGradient, for: .widget)
    }
}

struct Widget3_CombinedWidget: Widget {
    let kind = "Widget3_CombinedWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: FullWidgetConfigIntent.self, provider: CombinedProvider()) { entry in
            CombinedWidgetView(entry: entry)
        }
        .configurationDisplayName("3. Full Fitur CommutePulse")
        .description("Geser armada halte di atas, geser alternatif rute & peta di bawah, plus biaya hari ini.")
        .supportedFamilies([.systemLarge])
    }
}
