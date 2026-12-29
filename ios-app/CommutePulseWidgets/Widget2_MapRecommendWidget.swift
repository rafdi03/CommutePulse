import SwiftUI
import WidgetKit

struct FleetWidgetEntry: TimelineEntry {
    let date: Date
    let fleet: FleetWidgetDTO
    let mapImage: UIImage?
    let style: WidgetVisualStyle
}

struct FleetProvider: AppIntentTimelineProvider {
    typealias Entry = FleetWidgetEntry
    typealias Intent = FleetWidgetConfigIntent

    func placeholder(in context: Context) -> FleetWidgetEntry {
        let f = RustCoreBridge.shared.fetchFleetWidget(maxVehicles: 28)!
        return FleetWidgetEntry(date: Date(), fleet: f, mapImage: nil, style: .oled)
    }

    func snapshot(for configuration: FleetWidgetConfigIntent, in context: Context) async -> FleetWidgetEntry {
        let f = RustCoreBridge.shared.fetchFleetWidget(maxVehicles: 28)!
        return FleetWidgetEntry(date: Date(), fleet: f, mapImage: nil, style: configuration.style)
    }

    func timeline(for configuration: FleetWidgetConfigIntent, in context: Context) async -> Timeline<FleetWidgetEntry> {
        let now = Date()
        let f = RustCoreBridge.shared.fetchFleetWidget(maxVehicles: 30)!
        let img = await WidgetMapRenderer.snapshotFleet(
            vehicles: f.vehicles,
            size: CGSize(width: 340, height: 225)
        )
        let next = Calendar.current.date(byAdding: .minute, value: 5, to: now) ?? now.addingTimeInterval(300)
        return Timeline(entries: [FleetWidgetEntry(date: now, fleet: f, mapImage: img, style: configuration.style)], policy: .after(next))
    }
}

struct FleetWidgetView: View {
    let entry: FleetWidgetEntry

    var body: some View {
        let f = entry.fleet
        let st = entry.style
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if let img = entry.mapImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 225)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(st.cardFill)
                        .frame(height: 225)
                        .overlay(
                            Text("Memuat Peta Armada Jakarta…")
                                .font(.caption)
                                .foregroundStyle(st.secondaryText)
                        )
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(Theme.emerald)
                        .frame(width: 7, height: 7)
                    Text("\(f.totalLive) Armada Live")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("· \(f.updatedAtWib)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color(hex: "#CBD5E1"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 0.6))
                .padding(8)
            }

            HStack(spacing: 6) {
                ForEach(f.byOperator.prefix(5)) { stat in
                    VStack(spacing: 2) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: stat.accentHex))
                                .frame(width: 6, height: 6)
                            Text(stat.operatorShort)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(st.primaryText)
                        }
                        Text("\(stat.activeCount)")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color(hex: stat.accentHex))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(st.cardFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(st.cardBorder, lineWidth: 0.7)
                    )
                }
            }

            if let first = f.byOperator.first {
                HStack(spacing: 6) {
                    Circle().fill(Theme.emerald).frame(width: 6, height: 6)
                    Text(first.sampleStatus)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(st.secondaryText)
                        .lineLimit(1)
                }
            }
        }
        .containerBackground(st.bgGradient, for: .widget)
    }
}

struct Widget2_MapRecommendWidget: Widget {
    let kind = "Widget2_MapRecommendWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: FleetWidgetConfigIntent.self, provider: FleetProvider()) { entry in
            FleetWidgetView(entry: entry)
        }
        .configurationDisplayName("2. Seluruh Armada Realtime")
        .description("Menampilkan peta live seluruh armada KRL, MRT, TransJakarta, JakLingko, & LRT.")
        .supportedFamilies([.systemLarge])
    }
}
