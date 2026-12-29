import SwiftUI
import WidgetKit

struct ScheduleView: View {
    @State private var stopQuery: String = SharedStore.selectedStop
    @State private var armadaIdx: Int = SharedStore.stopArmadaIndex
    @State private var board: ScheduleBoardDTO?
    @State private var liveSummary: StationLiveSummary?
    @State private var isLoadingLive = false

    private let popularStops = [
        "St. Tanjung Barat",
        "MRT Fatmawati",
        "St. Bojong Gede",
        "MRT Cipete",
        "Dukuh Atas",
        "St. Manggarai"
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Search any Halte / Stasiun across Jakarta (7,978 halts embedded + Live API)
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Theme.textSecondary)
                        TextField("Cari halte / stasiun (mis. Tanjung Barat)", text: $stopQuery)
                            .textInputAutocapitalization(.words)
                            .foregroundStyle(.white)
                            .submitLabel(.search)
                            .onSubmit {
                                armadaIdx = 0
                                Task { await loadStop() }
                            }
                        Button("Cek") {
                            armadaIdx = 0
                            Task { await loadStop() }
                        }
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Theme.sky)
                        .foregroundStyle(.black)
                        .clipShape(Capsule())
                    }
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 16)

                    // Quick Halte Chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(popularStops, id: \.self) { stop in
                                Button {
                                    stopQuery = stop
                                    armadaIdx = 0
                                    Task { await loadStop() }
                                } label: {
                                    Text(stop)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(stopQuery.localizedCaseInsensitiveContains(stop) ? Theme.sky : Theme.card)
                                        .foregroundStyle(stopQuery.localizedCaseInsensitiveContains(stop) ? .black : .white)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    if let board {
                        scheduleCard(board)
                            .padding(.horizontal, 16)
                    }

                    if let live = liveSummary {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                    .foregroundStyle(Theme.emerald)
                                Text("Info Stasiun Realtime (Langsung dari iPhone)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            Divider().overlay(Theme.hairline)
                            infoRow("Kepadatan", value: live.crowdLevel)
                            infoRow("Pintu Keluar", value: live.exitsText)
                            infoRow("Transfer", value: live.transfersText)
                        }
                        .padding(14)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 12)
            }
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle("Jadwal Halte")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await loadStop() }
                    } label: {
                        if isLoadingLive {
                            ProgressView().tint(Theme.sky)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .task { await loadStop() }
        }
    }

    private func loadStop() async {
        let q = stopQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = q.isEmpty ? "St. Tanjung Barat" : q
        isLoadingLive = true
        defer { isLoadingLive = false }

        SharedStore.selectedStop = query
        SharedStore.stopArmadaIndex = armadaIdx

        guard let base = RustCoreBridge.shared.fetchStopSchedule(stop: query, armadaIndex: armadaIdx) else {
            return
        }
        board = base
        WidgetCenter.shared.reloadAllTimelines()

        async let enrichedTask = CommuteApiLive.shared.enrichScheduleBoard(base)
        async let summaryTask = CommuteApiLive.shared.fetchStationSummary(
            operatorCode: base.operatorCode,
            stationCode: base.stopCode
        )
        board = await enrichedTask
        liveSummary = await summaryTask
    }

    private func stepArmada(_ delta: Int) {
        let total = max(1, board?.totalModes ?? 1)
        armadaIdx = (armadaIdx + delta + total) % total
        Task { await loadStop() }
    }

    @ViewBuilder
    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
        }
    }

    @ViewBuilder
    private func scheduleCard(_ board: ScheduleBoardDTO) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(board.lineCode)
                    .font(.headline.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: board.accentHex))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(board.stopName)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(board.direction)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()

                HStack(spacing: 6) {
                    Button { stepArmada(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.bold())
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Circle())
                    }
                    Text("\(board.modeIndex + 1)/\(max(1, board.totalModes))")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .foregroundStyle(Theme.sky)
                    Button { stepArmada(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .frame(width: 28, height: 28)
                            .background(Theme.sky.opacity(0.2))
                            .foregroundStyle(Theme.sky)
                            .clipShape(Circle())
                    }
                }
            }

            Divider().overlay(Theme.hairline)

            ForEach(board.arrivals.prefix(4)) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.etaMinutes) menit lagi")
                            .font(.title3.bold())
                            .monospacedDigit()
                            .foregroundStyle(item.etaMinutes <= 5 ? Theme.emerald : .white)
                        Text("Tiba \(item.scheduledTime) WIB · \(item.crowdLevel)")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Text(Theme.formatRupiah(item.fareIdr))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.sky)
                }
                .padding(.vertical, 3)
            }

            HStack {
                Text("\(board.operatorName) · \(board.dataSource)")
                Spacer()
                Text(board.updatedAtWib)
            }
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
        }
        .padding(16)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.hairline, lineWidth: 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}
