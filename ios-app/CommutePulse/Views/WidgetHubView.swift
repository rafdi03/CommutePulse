import SwiftUI
import MapKit
import WidgetKit

struct WidgetHubView: View {
    private enum FieldFocus { case stop, from, to }

    @State private var styleRaw: String = SharedStore.widgetStyleRaw
    @State private var stopText: String = SharedStore.selectedStop
    @State private var stopIdx: Int = SharedStore.armadaIndex(for: SharedStore.selectedStop)
    @State private var stopBoard: ScheduleBoardDTO?

    @State private var fromText: String = SharedStore.fromStation
    @State private var toText: String = SharedStore.toStation
    @State private var priority: String = SharedStore.routePriorityRaw
    @State private var widget2ModeRaw: String = SharedStore.widget2ModeRaw
    @State private var recs: [RouteRecommendationDTO] = []
    @State private var altIdx: Int = 0
    @State private var fleet: FleetWidgetDTO?

    @State private var focused: FieldFocus? = nil
    @State private var suggestions: [StationDTO] = []
    @State private var todaySpend: Int = 0
    @State private var toast: String?

    private var st: WidgetVisualStyle {
        WidgetVisualStyle(rawValue: styleRaw) ?? .oled
    }

    private var activeRec: RouteRecommendationDTO? {
        guard !recs.isEmpty else { return nil }
        return recs[altIdx % recs.count]
    }

    private let quickStops = ["St. Tanjung Barat", "MRT Fatmawati", "St. Bojonggede", "MRT Cipete", "Dukuh Atas", "Pasar Minggu"]
    private let quickRoutes: [(String, String, String)] = [
        ("Tj. Barat → Fatmawati", "St. Tanjung Barat", "MRT Fatmawati Indomaret"),
        ("Bojonggede → Cipete", "St. Bojonggede", "MRT Cipete Raya"),
        ("Bekasi → Bundaran HI", "St. Bekasi", "MRT Bundaran HI"),
        ("Bogor → Kota", "St. Bogor", "St. Jakarta Kota")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 0. Global Theme Selector (mirrors immediately to all 3 Home Screen Widgets)
                    styleBar

                    // 1. WIDGET 1: Jadwal Antar Armada per Halte
                    widget1Section

                    // 2. WIDGET 2: Peta Monitoring & Rekomendasi Rute (Dari -> Ke)
                    widget2Section

                    // 3. WIDGET 3: Kombinasi Full Fitur
                    widget3Section

                    if let toast {
                        Text(toast)
                            .font(.caption.bold())
                            .foregroundStyle(Theme.emerald)
                            .padding(.bottom, 6)
                    }
                }
                .padding(.vertical, 10)
            }
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle("3 Widget Home Screen")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await loadAll() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(Theme.sky)
                    }
                }
            }
            .task { await loadAll() }
        }
    }

    // MARK: - 0. Theme Bar

    private var styleBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Gaya Tampilan ke-3 Widget iPhone")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(WidgetVisualStyle.allCases, id: \.rawValue) { item in
                        Button {
                            styleRaw = item.rawValue
                            SharedStore.widgetStyleRaw = item.rawValue
                            WidgetCenter.shared.reloadAllTimelines()
                        } label: {
                            Text(item.label)
                                .font(.caption.bold())
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(styleRaw == item.rawValue ? Theme.sky : Theme.card)
                                .foregroundStyle(styleRaw == item.rawValue ? .black : .white)
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - 1. Widget 1 Studio Card

    private var widget1Section: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("WIDGET 1 · JADWAL HALTE", badge: "Tahan Widget di Home untuk Edit")

            // Live Preview Widget 1
            if let b = stopBoard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        Text(b.lineCode)
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color(hex: b.accentHex))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        VStack(alignment: .leading, spacing: 1) {
                            Text(b.stopName)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(st.primaryText)
                                .lineLimit(1)
                            Text(b.direction)
                                .font(.system(size: 10))
                                .foregroundStyle(st.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            Button { shiftStopArmada(-1) } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 10, weight: .bold))
                                    .frame(width: 24, height: 24)
                                    .background(st.cardFill)
                                    .foregroundStyle(st.primaryText)
                                    .clipShape(Circle())
                            }
                            Text("\(b.modeIndex + 1)/\(max(1, b.totalModes))")
                                .font(.caption2.bold())
                                .monospacedDigit()
                                .foregroundStyle(Theme.sky)
                            Button { shiftStopArmada(1) } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .frame(width: 24, height: 24)
                                    .background(Theme.sky.opacity(0.24))
                                    .foregroundStyle(Theme.sky)
                                    .clipShape(Circle())
                            }
                        }
                    }

                    HStack(spacing: 7) {
                        ForEach(b.arrivals.prefix(3)) { a in
                            let soon = a.etaMinutes <= 5
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 2) {
                                    Text("\(a.etaMinutes)")
                                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(soon ? st.soonText : st.primaryText)
                                    Text("mnt")
                                        .font(.caption2.bold())
                                        .foregroundStyle(st.secondaryText)
                                }
                                Text("\(a.scheduledTime) WIB")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(st.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 13).fill(soon ? st.soonFill : st.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(st.cardBorder, lineWidth: 0.7))
                        }
                    }

                    HStack {
                        Text("\(b.operatorName) · \(Theme.formatRupiah(b.arrivals.first?.fareIdr ?? 0))")
                        Spacer()
                        Text(b.dataSource)
                    }
                    .font(.caption2)
                    .foregroundStyle(st.secondaryText)
                }
                .padding(14)
                .background(st.bgGradient)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(st.cardBorder, lineWidth: 0.8))
            }

            // Simple Halte Input + Autocomplete
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundStyle(Theme.sky)
                    TextField("Ketik Halte / Stasiun (mis. Tanjung Barat)", text: $stopText)
                        .textInputAutocapitalization(.words)
                        .foregroundStyle(.white)
                        .onChange(of: stopText) { _, val in
                            focused = .stop
                            suggestions = val.isEmpty ? [] : Array(RustCoreBridge.shared.searchStations(query: val).prefix(6))
                        }
                        .onSubmit {
                            focused = nil
                            stopIdx = 0
                            Task { await applyStop() }
                        }
                    Button("Pilih") {
                        focused = nil
                        stopIdx = 0
                        Task { await applyStop() }
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.sky)
                    .foregroundStyle(.black)
                    .clipShape(Capsule())
                }
                .padding(10)
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 13))

                if focused == .stop && !suggestions.isEmpty {
                    suggestionList { chosen in
                        stopText = chosen.name
                        focused = nil
                        suggestions = []
                        stopIdx = 0
                        Task { await applyStop() }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickStops, id: \.self) { qs in
                            Button(qs) {
                                stopText = qs
                                focused = nil
                                stopIdx = 0
                                Task { await applyStop() }
                            }
                            .font(.caption2.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(stopText.localizedCaseInsensitiveContains(qs) ? Theme.sky.opacity(0.25) : Theme.card)
                            .foregroundStyle(stopText.localizedCaseInsensitiveContains(qs) ? Theme.sky : Theme.textSecondary)
                            .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 2. Widget 2 Studio Card (Dari -> Ke + Peta + Perbandingan Waktu/Biaya/Jarak)

    private var widget2Section: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionHeader("WIDGET 2 · PETA & REKOMENDASI RUTE", badge: "")
                Spacer()
                Picker("", selection: $widget2ModeRaw) {
                    Text("Rute").tag(Widget2MapMode.routeMonitor.rawValue)
                    Text("Semua Armada").tag(Widget2MapMode.allFleet.rawValue)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
                .onChange(of: widget2ModeRaw) { _, val in
                    SharedStore.widget2ModeRaw = val
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }

            // Input Dari -> Ke Tujuan right above Widget 2
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Circle().fill(Theme.emerald).frame(width: 8, height: 8)
                    TextField("Dari titik awal (mis. Bojong Gede)", text: $fromText)
                        .textInputAutocapitalization(.words)
                        .foregroundStyle(.white)
                        .onChange(of: fromText) { _, val in
                            focused = .from
                            suggestions = val.isEmpty ? [] : Array(RustCoreBridge.shared.searchStations(query: val).prefix(6))
                        }
                        .onSubmit { focused = nil; applyRoute() }
                }
                Divider().overlay(Theme.hairline)
                HStack(spacing: 8) {
                    Image(systemName: "mappin.circle.fill").font(.caption).foregroundStyle(.red)
                    TextField("Ke tujuan (mis. MRT Cipete)", text: $toText)
                        .textInputAutocapitalization(.words)
                        .foregroundStyle(.white)
                        .onChange(of: toText) { _, val in
                            focused = .to
                            suggestions = val.isEmpty ? [] : Array(RustCoreBridge.shared.searchStations(query: val).prefix(6))
                        }
                        .onSubmit { focused = nil; applyRoute() }
                    Button {
                        let tmp = fromText
                        fromText = toText
                        toText = tmp
                        applyRoute()
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle.fill").foregroundStyle(Theme.sky)
                    }
                    Button("Cari") { focused = nil; applyRoute() }
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.sky)
                        .foregroundStyle(.black)
                        .clipShape(Capsule())
                }
            }
            .padding(11)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            if (focused == .from || focused == .to) && !suggestions.isEmpty {
                suggestionList { chosen in
                    if focused == .from { fromText = chosen.name } else { toText = chosen.name }
                    focused = nil
                    suggestions = []
                    applyRoute()
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickRoutes, id: \.0) { lbl, f, t in
                        Button(lbl) {
                            fromText = f
                            toText = t
                            focused = nil
                            applyRoute()
                        }
                        .font(.caption2.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(fromText == f && toText == t ? Theme.sky.opacity(0.25) : Theme.card)
                        .foregroundStyle(fromText == f && toText == t ? Theme.sky : Theme.textSecondary)
                        .clipShape(Capsule())
                    }
                }
            }

            Picker("Prioritas", selection: $priority) {
                Text("Terbaik").tag("balanced")
                Text("Tercepat").tag("fastest")
                Text("Termurah").tag("cheapest")
                Text("Terdekat").tag("shortest")
            }
            .pickerStyle(.segmented)
            .onChange(of: priority) { _, _ in applyRoute() }

            // Live Preview Widget 2
            VStack(alignment: .leading, spacing: 8) {
                if widget2ModeRaw == Widget2MapMode.allFleet.rawValue, let fleet {
                    HStack {
                        Circle().fill(Theme.emerald).frame(width: 7, height: 7)
                        Text("\(fleet.totalLive) Armada Aktif Jabodetabek")
                            .font(.caption.bold())
                            .foregroundStyle(st.primaryText)
                        Spacer()
                        Text(fleet.updatedAtWib).font(.caption2).foregroundStyle(st.secondaryText)
                    }
                    HStack(spacing: 6) {
                        ForEach(fleet.byOperator.prefix(5)) { m in
                            VStack(spacing: 2) {
                                Text(m.operatorShort).font(.caption2.bold()).foregroundStyle(st.secondaryText)
                                Text("\(m.activeCount)").font(.subheadline.bold()).foregroundStyle(Color(hex: m.accentHex))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 11).fill(st.cardFill))
                        }
                    }
                } else if let rec = activeRec {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(fromText) → \(toText)")
                                .font(.caption.bold())
                                .foregroundStyle(st.primaryText)
                                .lineLimit(1)
                            Text("\(rec.badge) · \(rec.title)")
                                .font(.caption2.bold())
                                .foregroundStyle(Theme.sky)
                        }
                        Spacer()
                        if recs.count > 1 {
                            Button { shiftRouteAlt(-1) } label: {
                                Image(systemName: "chevron.left").font(.caption2.bold()).frame(width: 22, height: 22).background(st.cardFill).clipShape(Circle())
                            }
                            Text("\(altIdx + 1)/\(recs.count)").font(.caption2.bold()).monospacedDigit().foregroundStyle(st.secondaryText)
                            Button { shiftRouteAlt(1) } label: {
                                Image(systemName: "chevron.right").font(.caption2.bold()).frame(width: 22, height: 22).background(Theme.sky.opacity(0.24)).foregroundStyle(Theme.sky).clipShape(Circle())
                            }
                        }
                    }

                    let coords = rec.legs.flatMap { $0.polyline.map(\.clLocation) }
                    Map {
                        if coords.count >= 2 {
                            MapPolyline(coordinates: coords).stroke(Color(hex: rec.monitoredVehicle.accentHex), lineWidth: 4)
                        }
                        Annotation(rec.monitoredVehicle.routeCode, coordinate: rec.monitoredVehicle.currentCoord.clLocation) {
                            Image(systemName: "bus.fill")
                                .font(.caption2.bold())
                                .padding(5)
                                .background(Color(hex: rec.monitoredVehicle.accentHex))
                                .foregroundStyle(.white)
                                .clipShape(Circle())
                        }
                    }
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    HStack(spacing: 6) {
                        statPill("WAKTU", "\(rec.totalDurationMin) mnt", st.primaryText)
                        statPill("BIAYA", Theme.formatRupiah(rec.totalFareIdr), st.soonText)
                        statPill("JARAK", String(format: "%.1f km", rec.totalDistanceKm), Theme.sky)
                        statPill("SKOR", String(format: "%.0f", rec.overallScore), Theme.emerald)
                    }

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
                        todaySpend = RustCoreBridge.shared.fetchCostSummary()?.todayIdr ?? todaySpend
                        toast = "Tersimpan ke Track Biaya: \(Theme.formatRupiah(rec.totalFareIdr))"
                        WidgetCenter.shared.reloadAllTimelines()
                    } label: {
                        Text("+ Pilih & Catat Ongkos Rute Ini")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Theme.emerald.opacity(0.18))
                            .foregroundStyle(Theme.emerald)
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                    }
                }
            }
            .padding(14)
            .background(st.bgGradient)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(st.cardBorder, lineWidth: 0.8))
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 3. Widget 3 Preview (Kombinasi Dual Slider)

    private var widget3Section: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("WIDGET 3 · FULL KOMBINASI", badge: "Otomatis sinkron Widget 1 + 2 + Biaya")

            VStack(alignment: .leading, spacing: 8) {
                if let b = stopBoard {
                    HStack {
                        Text(b.lineCode)
                            .font(.caption2.bold())
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color(hex: b.accentHex)).foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        Text("\(b.stopName) · \(b.arrivals.first?.etaMinutes ?? 0)m lagi")
                            .font(.caption.bold())
                            .foregroundStyle(st.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Button { shiftStopArmada(-1) } label: { Image(systemName: "chevron.left").font(.caption2.bold()) }
                        Button { shiftStopArmada(1) } label: { Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(Theme.sky) }
                    }
                }

                if let rec = activeRec {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rec.title).font(.subheadline.bold()).foregroundStyle(st.primaryText)
                            Text("\(rec.totalDurationMin) mnt · \(Theme.formatRupiah(rec.totalFareIdr)) · \(String(format: "%.1f km", rec.totalDistanceKm))")
                                .font(.caption2).foregroundStyle(st.secondaryText)
                        }
                        Spacer()
                        Text("Hari ini \(Theme.formatSpend(todaySpend))")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(st.soonFill).foregroundStyle(st.soonText)
                            .clipShape(Capsule())
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(st.cardFill))
                }
            }
            .padding(14)
            .background(st.bgGradient)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(st.cardBorder, lineWidth: 0.8))
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String, badge: String) -> some View {
        HStack {
            Text(title)
                .font(.caption2.bold())
                .tracking(0.6)
                .foregroundStyle(Theme.sky)
            Spacer()
            if !badge.isEmpty {
                Text(badge).font(.caption2).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func statPill(_ title: String, _ val: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 8.5, weight: .bold)).foregroundStyle(st.secondaryText)
            Text(val).font(.caption.bold()).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(st.cardFill))
    }

    private func suggestionList(onPick: @escaping (StationDTO) -> Void) -> some View {
        VStack(spacing: 0) {
            ForEach(suggestions) { item in
                Button {
                    onPick(item)
                } label: {
                    HStack {
                        Text(item.name).font(.caption.bold()).foregroundStyle(.white)
                        Spacer()
                        Text(item.operatorShort).font(.caption2).foregroundStyle(Theme.sky)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                }
                Divider().overlay(Theme.hairline)
            }
        }
        .background(Theme.subtleCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func loadAll() async {
        await applyStop()
        applyRoute()
        fleet = RustCoreBridge.shared.fetchFleetWidget(maxVehicles: 28)
        todaySpend = RustCoreBridge.shared.fetchCostSummary()?.todayIdr ?? 0
    }

    private func applyStop() async {
        let q = stopText.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = q.isEmpty ? "St. Tanjung Barat" : q
        SharedStore.selectedStop = target
        SharedStore.setArmadaIndex(stopIdx, for: target)
        if let base = RustCoreBridge.shared.fetchStopSchedule(stop: target, armadaIndex: stopIdx) {
            stopBoard = base
            WidgetCenter.shared.reloadAllTimelines()
            stopBoard = await CommuteApiLive.shared.enrichScheduleBoard(base)
        }
    }

    private func shiftStopArmada(_ delta: Int) {
        let total = max(1, stopBoard?.totalModes ?? 1)
        stopIdx = (stopIdx + delta + total) % total
        Task { await applyStop() }
    }

    private func applyRoute() {
        let f = fromText.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = toText.trimmingCharacters(in: .whitespacesAndNewlines)
        let fromQ = f.isEmpty ? "St. Tanjung Barat" : f
        let toQ = t.isEmpty ? "MRT Fatmawati Indomaret" : t
        SharedStore.fromStation = fromQ
        SharedStore.toStation = toQ
        SharedStore.routePriorityRaw = priority
        recs = RustCoreBridge.shared.recommendRoutes(from: fromQ, to: toQ, priority: priority)?.recommendations ?? []
        altIdx = recs.isEmpty ? 0 : SharedStore.routeAltIndex(forFrom: fromQ, to: toQ) % recs.count
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func shiftRouteAlt(_ delta: Int) {
        guard !recs.isEmpty else { return }
        altIdx = (altIdx + delta + recs.count) % recs.count
        SharedStore.setRouteAltIndex(altIdx, forFrom: fromText, to: toText)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
