import SwiftUI
import WidgetKit

struct ScheduleEntry: TimelineEntry {
    let date: Date
    let board: ScheduleBoardDTO
    let stopQuery: String
    let style: WidgetVisualStyle
}

struct ScheduleProvider: AppIntentTimelineProvider {
    typealias Entry = ScheduleEntry
    typealias Intent = StopWidgetConfigIntent

    func placeholder(in context: Context) -> ScheduleEntry {
        let fallback = RustCoreBridge.shared.fetchStopSchedule(stop: "St. Tanjung Barat", armadaIndex: 0)!
        return ScheduleEntry(date: Date(), board: fallback, stopQuery: "St. Tanjung Barat", style: SharedStore.widgetStyle)
    }

    func snapshot(for configuration: StopWidgetConfigIntent, in context: Context) async -> ScheduleEntry {
        let q = configuration.stop?.id ?? SharedStore.selectedStop
        let style = configuration.style ?? SharedStore.widgetStyle
        let idx = SharedStore.armadaIndex(for: q)
        let board = RustCoreBridge.shared.fetchStopSchedule(stop: q, armadaIndex: idx)!
        return ScheduleEntry(date: Date(), board: board, stopQuery: q, style: style)
    }

    func timeline(for configuration: StopWidgetConfigIntent, in context: Context) async -> Timeline<ScheduleEntry> {
        let now = Date()
        let q = configuration.stop?.id ?? SharedStore.selectedStop
        let style = configuration.style ?? SharedStore.widgetStyle
        let idx = SharedStore.armadaIndex(for: q)
        let base = RustCoreBridge.shared.fetchStopSchedule(stop: q, armadaIndex: idx)!
        let enriched = await CommuteApiLive.shared.enrichScheduleBoard(base)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 4, to: now) ?? now.addingTimeInterval(240)
        return Timeline(
            entries: [ScheduleEntry(date: now, board: enriched, stopQuery: q, style: style)],
            policy: .after(nextRefresh)
        )
    }
}

struct ScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleEntry

    var body: some View {
        let b = entry.board
        let st = entry.style
        let accent = Color(hex: b.accentHex)

        VStack(alignment: .leading, spacing: 8) {
            // Top bar: Stop name + Interactive Armada Switcher (< 1/N >) directly on Home Screen
            HStack(spacing: 6) {
                Text(b.lineCode)
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(accent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(b.stopName)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(st.primaryText)
                        .lineLimit(1)
                    if family != .systemSmall {
                        Text(b.direction)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(st.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Button(intent: SwitchModeIntent(step: -1, total: b.totalModes, stopName: entry.stopQuery)) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(st.cardFill)
                            .foregroundStyle(st.primaryText)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button(intent: SwitchModeIntent(step: 1, total: b.totalModes, stopName: entry.stopQuery)) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(Theme.sky.opacity(0.24))
                            .foregroundStyle(Theme.sky)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Tabular ETA Cards
            HStack(spacing: 7) {
                ForEach(b.arrivals.prefix(family == .systemSmall ? 2 : 3)) { item in
                    let isSoon = item.etaMinutes <= 5
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(item.etaMinutes)")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isSoon ? st.soonText : st.primaryText)
                            Text("mnt")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(isSoon ? st.soonText.opacity(0.85) : st.secondaryText)
                        }
                        Text("\(item.scheduledTime) WIB")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(st.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isSoon ? st.soonFill : st.cardFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(isSoon ? Theme.emerald.opacity(0.45) : st.cardBorder, lineWidth: 0.7)
                    )
                }
            }

            Spacer(minLength: 0)

            HStack {
                Text("\(b.operatorName) · \(Theme.formatRupiah(b.arrivals.first?.fareIdr ?? 0))")
                Spacer()
                Text("Armada \(b.modeIndex + 1)/\(max(1, b.totalModes))")
                    .foregroundStyle(Theme.sky)
            }
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(st.secondaryText)
        }
        .containerBackground(st.bgGradient, for: .widget)
    }
}

struct Widget1_ScheduleWidget: Widget {
    let kind = "Widget1_ScheduleWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: StopWidgetConfigIntent.self, provider: ScheduleProvider()) { entry in
            ScheduleWidgetView(entry: entry)
        }
        .configurationDisplayName("1. Jadwal Armada Halte")
        .description("Tahan widget → Edit Widget untuk pilih halte, lalu geser semua armada yang lewat halte itu.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
