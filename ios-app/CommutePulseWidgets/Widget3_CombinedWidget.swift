import SwiftUI
import WidgetKit

struct CombinedEntry: TimelineEntry {
    let date: Date
    let board: ScheduleBoardDTO
    let payload: CombinedWidgetDTO
    let mapImage: UIImage?
    let stopQuery: String
    let style: WidgetVisualStyle
}

struct CombinedProvider: AppIntentTimelineProvider {
    typealias Entry = CombinedEntry
    typealias Intent = FullWidgetConfigIntent

    func placeholder(in context: Context) -> CombinedEntry {
        let b = RustCoreBridge.shared.fetchStopSchedule(stop: "St. Tanjung Barat", armadaIndex: 0)!
        let p = RustCoreBridge.shared.fetchCombined(modeIndex: 0, from: "St Tanjung Barat", to: "MRT Fatmawati")!
        return CombinedEntry(date: Date(), board: b, payload: p, mapImage: nil, stopQuery: "St. Tanjung Barat", style: .oled)
    }

    func snapshot(for configuration: FullWidgetConfigIntent, in context: Context) async -> CombinedEntry {
        let stopQ = configuration.stop?.id ?? "St. Tanjung Barat"
        let fromQ = configuration.fromStop?.id ?? "St. Tanjung Barat"
        let toQ = configuration.toStop?.id ?? "MRT Fatmawati Indomaret"
        let idx = SharedStore.armadaIndex(for: stopQ)
        let b = RustCoreBridge.shared.fetchStopSchedule(stop: stopQ, armadaIndex: idx)!
        let p = RustCoreBridge.shared.fetchCombined(modeIndex: idx, from: fromQ, to: toQ)!
        return CombinedEntry(date: Date(), board: b, payload: p, mapImage: nil, stopQuery: stopQ, style: configuration.style)
    }

    func timeline(for configuration: FullWidgetConfigIntent, in context: Context) async -> Timeline<CombinedEntry> {
        let now = Date()
        let stopQ = configuration.stop?.id ?? "St. Tanjung Barat"
        let fromQ = configuration.fromStop?.id ?? "St. Tanjung Barat"
        let toQ = configuration.toStop?.id ?? "MRT Fatmawati Indomaret"
        let idx = SharedStore.armadaIndex(for: stopQ)
        let base = RustCoreBridge.shared.fetchStopSchedule(stop: stopQ, armadaIndex: idx)!
        async let enrichedTask = CommuteApiLive.shared.enrichScheduleBoard(base)

        let recs = RustCoreBridge.shared.recommendRoutes(
            from: fromQ,
            to: toQ,
            priority: configuration.priority.rawValue
        )
        let baseComb = RustCoreBridge.shared.fetchCombined(modeIndex: idx, from: fromQ, to: toQ)!
        let topRoute = recs?.recommendations.first ?? baseComb.topRoute
        let finalPayload = CombinedWidgetDTO(
            schedule: baseComb.schedule,
            topRoute: topRoute,
            alternatives: Array((recs?.recommendations ?? []).dropFirst()),
            todaySpendIdr: baseComb.todaySpendIdr,
            updatedAtWib: baseComb.updatedAtWib
        )

        var img: UIImage? = nil
        if let top = topRoute {
            img = await WidgetMapRenderer.snapshot(
                polyline: top.legs.flatMap(\.polyline),
                vehicle: top.monitoredVehicle,
                size: CGSize(width: 340, height: 112)
            )
        }
        let b = await enrichedTask
        let next = Calendar.current.date(byAdding: .minute, value: 4, to: now) ?? now.addingTimeInterval(240)
        return Timeline(
            entries: [CombinedEntry(date: now, board: b, payload: finalPayload, mapImage: img, stopQuery: stopQ, style: configuration.style)],
            policy: .after(next)
        )
    }
}

struct CombinedWidgetView: View {
    let entry: CombinedEntry

    var body: some View {
        let s = entry.board
        let st = entry.style
        VStack(alignment: .leading, spacing: 8) {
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
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(item.etaMinutes <= 5 ? st.soonFill : st.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(st.cardBorder, lineWidth: 0.6))
                }
            }

            ZStack(alignment: .bottomLeading) {
                if let img = entry.mapImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(st.cardFill)
                        .frame(height: 112)
                }

                if let top = entry.payload.topRoute {
                    HStack(spacing: 5) {
                        Circle().fill(Theme.emerald).frame(width: 6, height: 6)
                        Text(top.monitoredVehicle.statusText)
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

            if let top = entry.payload.topRoute {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(top.title)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(st.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Text("Hari ini \(Theme.formatSpend(entry.payload.todaySpendIdr))")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(st.soonFill)
                            .foregroundStyle(st.soonText)
                            .clipShape(Capsule())
                    }
                    HStack(spacing: 10) {
                        Text("\(top.totalDurationMin) mnt")
                        Text("·")
                        Text(Theme.formatRupiah(top.totalFareIdr))
                            .foregroundStyle(Theme.sky)
                        Text("·")
                        Text("\(String(format: "%.1f", top.totalDistanceKm)) km")
                    }
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(st.secondaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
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
        .description("Tahan widget → Edit Widget untuk pilih halte, asal/tujuan, & tema.")
        .supportedFamilies([.systemLarge])
    }
}
