import SwiftUI
import MapKit
import WidgetKit

struct RoutePlannerView: View {
    @State private var fromText: String = SharedStore.fromStation
    @State private var toText: String = SharedStore.toStation
    @State private var priority: String = "balanced"
    @State private var result: RouteQueryResultDTO?
    @State private var selectedRecId: String?
    @State private var savedToast: String?

    private let quickCorridors: [(String, String, String)] = [
        ("St. Tanjung Barat → MRT Fatmawati", "St Tanjung Barat", "MRT Fatmawati"),
        ("St. Bojong Gede → MRT Cipete", "St Bojong Gede", "MRT Cipete"),
        ("St. Bojong Gede → MRT Fatmawati", "St Bojong Gede", "MRT Fatmawati"),
        ("St. Tanjung Barat → MRT Cipete", "St Tanjung Barat", "MRT Cipete")
    ]

    var selectedRoute: RouteRecommendationDTO? {
        guard let recs = result?.recommendations else { return nil }
        return recs.first(where: { $0.id == selectedRecId }) ?? recs.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Standalone Origin & Destination Search Bars (runs on Rust graph inside iPhone)
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(Theme.emerald)
                            TextField("Dari stasiun / halte", text: $fromText)
                                .textInputAutocapitalization(.words)
                                .foregroundStyle(.white)
                                .submitLabel(.search)
                                .onSubmit(runSearch)
                        }
                        Divider().overlay(Theme.hairline)
                        HStack(spacing: 8) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                            TextField("Ke tujuan (misal MRT Cipete)", text: $toText)
                                .textInputAutocapitalization(.words)
                                .foregroundStyle(.white)
                                .submitLabel(.search)
                                .onSubmit(runSearch)
                            Button {
                                let tmp = fromText
                                fromText = toText
                                toText = tmp
                                runSearch()
                            } label: {
                                Image(systemName: "arrow.up.arrow.down.circle.fill")
                                    .foregroundStyle(Theme.sky)
                            }
                            Button("Cari") { runSearch() }
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Theme.sky)
                                .foregroundStyle(.black)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 16)

                    // Quick Corridor Chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickCorridors, id: \.0) { label, f, t in
                                Button {
                                    fromText = f
                                    toText = t
                                    runSearch()
                                } label: {
                                    Text(label)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(fromText == f && toText == t ? Theme.sky : Theme.card)
                                        .foregroundStyle(fromText == f && toText == t ? .black : .white)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Priority Picker (Waktu, Biaya, Jarak)
                    Picker("Prioritas", selection: $priority) {
                        Text("Seimbang").tag("balanced")
                        Text("Tercepat").tag("fastest")
                        Text("Termurah").tag("cheapest")
                        Text("Terdekat").tag("shortest")
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .onChange(of: priority) { _, _ in runSearch() }

                    // Live Monitoring Map
                    if let route = selectedRoute {
                        routeMapCard(route)
                            .padding(.horizontal, 16)
                    }

                    // Recommendations List
                    if let recs = result?.recommendations {
                        VStack(spacing: 10) {
                            ForEach(recs) { rec in
                                recommendationCard(rec, isSelected: rec.id == selectedRoute?.id)
                                    .onTapGesture { selectedRecId = rec.id }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    if let toast = savedToast {
                        Text(toast)
                            .font(.caption.bold())
                            .foregroundStyle(Theme.emerald)
                            .padding(.top, 4)
                    }
                }
                .padding(.vertical, 12)
            }
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle("Rute & Monitoring")
            .onAppear(perform: runSearch)
        }
    }

    private func runSearch() {
        SharedStore.fromStation = fromText
        SharedStore.toStation = toText
        result = RustCoreBridge.shared.recommendRoutes(from: fromText, to: toText, priority: priority)
        selectedRecId = result?.recommendations.first?.id
        WidgetCenter.shared.reloadAllTimelines()
    }

    @ViewBuilder
    private func routeMapCard(_ route: RouteRecommendationDTO) -> some View {
        let allCoords = route.legs.flatMap { $0.polyline.map(\.clLocation) }
        let vehicleCoord = route.monitoredVehicle.currentCoord.clLocation

        VStack(alignment: .leading, spacing: 8) {
            Map {
                if allCoords.count >= 2 {
                    MapPolyline(coordinates: allCoords)
                        .stroke(Color(hex: route.monitoredVehicle.accentHex), lineWidth: 4)
                }
                Annotation(route.monitoredVehicle.routeCode, coordinate: vehicleCoord) {
                    VStack(spacing: 2) {
                        Image(systemName: "bus.fill")
                            .font(.caption.bold())
                            .padding(6)
                            .background(Color(hex: route.monitoredVehicle.accentHex))
                            .foregroundStyle(.white)
                            .clipShape(Circle())
                    }
                }
            }
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            HStack {
                Circle().fill(Theme.emerald).frame(width: 8, height: 8)
                Text(route.monitoredVehicle.statusText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(Int(route.monitoredVehicle.progressRatio * 100))% rute")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 4)
        }
        .padding(12)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func recommendationCard(_ rec: RouteRecommendationDTO, isSelected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(rec.badge)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.sky.opacity(0.2))
                    .foregroundStyle(Theme.sky)
                    .clipShape(Capsule())
                Spacer()
                Text("Skor \(String(format: "%.1f", rec.overallScore))")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.emerald)
            }

            Text(rec.title)
                .font(.headline)
                .foregroundStyle(.white)

            Text(rec.summary)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)

            HStack(spacing: 14) {
                Label("\(rec.totalDurationMin) mnt", systemImage: "clock")
                Label(Theme.formatRupiah(rec.totalFareIdr), systemImage: "banknote")
                Label("\(String(format: "%.1f", rec.totalDistanceKm)) km", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)

            Button {
                let op = rec.legs.first?.operatorCode ?? "TJ"
                RustCoreBridge.shared.recordCost(
                    from: fromText,
                    to: toText,
                    operatorCode: op,
                    summary: rec.title,
                    fareIdr: rec.totalFareIdr,
                    durationMin: rec.totalDurationMin,
                    distanceKm: rec.totalDistanceKm
                )
                savedToast = "Tersimpan ke Cost Tracker: \(Theme.formatRupiah(rec.totalFareIdr))"
                WidgetCenter.shared.reloadAllTimelines()
            } label: {
                Text("Pilih & Catat Biaya")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.1))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .background(Theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isSelected ? Theme.sky : Color.clear, lineWidth: 1.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
