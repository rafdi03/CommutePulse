import SwiftUI

struct CostTrackerView: View {
    @State private var summary: CostSummaryDTO?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let s = summary {
                        HStack(spacing: 10) {
                            metricBox("Hari Ini", Theme.formatRupiah(s.todayIdr), Theme.emerald)
                            metricBox("7 Hari", Theme.formatRupiah(s.thisWeekIdr), Theme.sky)
                            metricBox("Bulan Ini", Theme.formatRupiah(s.thisMonthIdr), .white)
                        }
                        .padding(.horizontal, 16)

                        if !s.byOperator.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Pengeluaran per Operator")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                ForEach(s.byOperator) { item in
                                    HStack {
                                        Circle()
                                            .fill(Color(hex: item.accentHex))
                                            .frame(width: 10, height: 10)
                                        Text("\(item.operatorName) (\(item.tripCount)x)")
                                            .font(.subheadline)
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text(Theme.formatRupiah(item.totalIdr))
                                            .font(.subheadline.bold())
                                            .foregroundStyle(Theme.sky)
                                    }
                                }
                            }
                            .padding(14)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.horizontal, 16)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Riwayat Perjalanan (\(s.totalTrips))")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)

                            if s.recentEntries.isEmpty {
                                Text("Belum ada catatan perjalanan. Pilih rute di tab Rute & Peta lalu ketuk \"Pilih & Catat Biaya\".")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            } else {
                                ForEach(s.recentEntries) { entry in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(entry.fromName) → \(entry.toName)")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white)
                                            Text("\(entry.routeSummary) · \(entry.timestampWib)")
                                                .font(.caption2)
                                                .foregroundStyle(Theme.textSecondary)
                                        }
                                        Spacer()
                                        Text(Theme.formatRupiah(entry.fareIdr))
                                            .font(.subheadline.bold())
                                            .foregroundStyle(Theme.emerald)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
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
            .navigationTitle("Track Biaya Transport")
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        summary = RustCoreBridge.shared.fetchCostSummary()
    }

    private func metricBox(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.subheadline.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
