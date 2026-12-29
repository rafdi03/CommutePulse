import Foundation

struct StationLiveSummary {
    let crowdLevel: String
    let exitsText: String
    let transfersText: String
}

/// Direct HTTPS client running right on the iPhone (`URLSession`) against
/// `https://api.commute.shiorilabs.id` — zero laptop/home server required.
/// Automatically falls back to the embedded Rust GTFS engine when underground/offline.
final class CommuteApiLive {
    static let shared = CommuteApiLive()
    private let baseURL = "https://api.commute.shiorilabs.id"

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 3.5
        cfg.timeoutIntervalForResource = 5.5
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    func apiOperatorCode(_ op: String) -> String {
        switch op.uppercased() {
        case "KRL", "KCI": return "KCI"
        case "MRT", "MRTJ": return "MRTJ"
        case "LRT", "LRTJBDB": return "LRTJBDB"
        case "LRTJ": return "LRTJ"
        case "JAK", "JAKLINGKO": return "JAK"
        default: return "TJ"
        }
    }

    private func getJSONObject(_ path: String) async -> [String: Any]? {
        guard let url = URL(string: baseURL + path) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("CommutePulse-iOS/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }
        return obj
    }

    /// Fetch live density label (`Lancar` / `Agak Padat` / `Padat`) for the current WIB hour.
    func fetchDensityLabel(operatorCode: String, stationCode: String) async -> String? {
        let op = apiOperatorCode(operatorCode)
        let code = stationCode.uppercased()
        guard let json = await getJSONObject("/stations/\(op)/\(code)/density"),
              let data = json["data"] as? [String: Any],
              let hours = data["hours"] as? [[String: Any]]
        else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? TimeZone(secondsFromGMT: 7 * 3600)!
        let curHour = cal.component(.hour, from: Date())
        guard let slot = hours.first(where: { ($0["hour"] as? Int) == curHour }),
              let level = slot["level"] as? [String: Any],
              let maxLvl = level["max"] as? Int
        else {
            return nil
        }
        switch maxLvl {
        case ...0: return "Lancar"
        case 1: return "Normal"
        case 2: return "Agak Padat"
        default: return "Padat"
        }
    }

    /// Fetch upcoming live departures from `api.commute.shiorilabs.id` for this station & line.
    func fetchUpcomingArrivals(
        operatorCode: String,
        stationCode: String,
        lineCode: String,
        fareFallback: Int,
        headwayFallback: Int,
        crowdLabel: String?
    ) async -> [ArrivalItemDTO] {
        let op = apiOperatorCode(operatorCode)
        let code = stationCode.uppercased()
        let lineClean = lineCode.trimmingCharacters(in: .whitespacesAndNewlines)

        var rawItems: [[String: Any]] = []
        if let resLine = await getJSONObject("/stations/\(op)/\(code)/timetable/\(lineClean)"),
           let arr = resLine["data"] as? [[String: Any]], !arr.isEmpty {
            rawItems = arr
        } else if let resAll = await getJSONObject("/stations/\(op)/\(code)/timetable"),
                  let arr = resAll["data"] as? [[String: Any]], !arr.isEmpty {
            let lineFiltered = arr.filter {
                let lc = ($0["lineCode"] as? String) ?? ""
                return lc.caseInsensitiveCompare(lineClean) == .orderedSame
            }
            rawItems = lineFiltered.isEmpty ? arr : lineFiltered
        }

        guard !rawItems.isEmpty else { return [] }

        var cal = Calendar(identifier: .gregorian)
        let jakarta = TimeZone(identifier: "Asia/Jakarta") ?? TimeZone(secondsFromGMT: 7 * 3600)!
        cal.timeZone = jakarta
        let comps = cal.dateComponents([.hour, .minute, .second], from: Date())
        let nowSecs = (comps.hour ?? 0) * 3600 + (comps.minute ?? 0) * 60 + (comps.second ?? 0)

        struct Candidate {
            let etaMin: Int
            let hhmm: String
            let boundFor: String
            let line: String
        }

        var upcoming: [Candidate] = []
        for row in rawItems {
            guard let depStr = row["estimatedDeparture"] as? String ?? row["estimatedArrival"] as? String else {
                continue
            }
            let parts = depStr.split(separator: ":").compactMap { Int($0) }
            guard parts.count >= 2 else { continue }
            let depSecs = parts[0] * 3600 + parts[1] * 60 + (parts.count > 2 ? parts[2] : 0)
            var diffSecs = depSecs - nowSecs
            if diffSecs < -1800 {
                diffSecs += 86_400 // Next-day early departure wrap
            }
            if diffSecs < 0 || diffSecs > 14_400 { continue } // Next 4 hours only

            let etaMin = max(1, Int(ceil(Double(diffSecs) / 60.0)))
            let hhmm = String(format: "%02d:%02d", parts[0], parts[1])
            let dest = (row["boundFor"] as? String) ?? lineClean
            let lc = (row["lineCode"] as? String) ?? lineClean
            upcoming.append(Candidate(etaMin: etaMin, hhmm: hhmm, boundFor: dest, line: lc))
        }

        upcoming.sort { $0.etaMin < $1.etaMin }
        var seenTimes = Set<String>()
        var out: [ArrivalItemDTO] = []
        for item in upcoming {
            let key = "\(item.hhmm)-\(item.boundFor)"
            if !seenTimes.insert(key).inserted { continue }
            out.append(ArrivalItemDTO(
                routeCode: item.line,
                operatorCode: operatorCode,
                destination: item.boundFor,
                etaMinutes: item.etaMin,
                scheduledTime: item.hhmm,
                headwayMinutes: headwayFallback,
                crowdLevel: crowdLabel ?? "Live API",
                fareIdr: fareFallback,
                isLive: true
            ))
            if out.count >= 6 { break }
        }
        return out
    }

    /// Fetch density + exits + transfers directly on the phone for any station screen.
    func fetchStationSummary(operatorCode: String, stationCode: String) async -> StationLiveSummary {
        let op = apiOperatorCode(operatorCode)
        let code = stationCode.uppercased()

        async let densityTask = fetchDensityLabel(operatorCode: op, stationCode: code)
        async let exitsTask = getJSONObject("/stations/\(op)/\(code)/exits")
        async let transfersTask = getJSONObject("/stations/\(op)/\(code)/transfers")

        let crowd = await densityTask ?? "Lancar"

        let exitsList = (await exitsTask)?["data"] as? [[String: Any]] ?? []
        let exitNames = exitsList.prefix(3).compactMap {
            ($0["name"] as? String) ?? ($0["label"] as? String) ?? ($0["code"] as? String)
        }
        let exitsText = exitNames.isEmpty ? "Pintu utama" : exitNames.joined(separator: " · ")

        let transList = (await transfersTask)?["data"] as? [[String: Any]] ?? []
        let transNames = transList.prefix(3).compactMap {
            ($0["stationName"] as? String) ?? ($0["lineCode"] as? String) ?? ($0["name"] as? String)
        }
        let transfersText = transNames.isEmpty ? "Terhubung feeder TJ & JakLingko" : transNames.joined(separator: " · ")

        return StationLiveSummary(crowdLevel: crowd, exitsText: exitsText, transfersText: transfersText)
    }

    /// Enrich a local Rust `ScheduleBoardDTO` with live `api.commute.shiorilabs.id` data.
    /// Zero-latency safe: preserves local Rust GTFS schedule whenever offline or unsupported.
    func enrichScheduleBoard(_ board: ScheduleBoardDTO) async -> ScheduleBoardDTO {
        let fare = board.arrivals.first?.fareIdr ?? 3500
        let hw = board.arrivals.first?.headwayMinutes ?? 10

        async let densityTask = fetchDensityLabel(operatorCode: board.operatorCode, stationCode: board.stopCode)
        async let arrivalsTask = fetchUpcomingArrivals(
            operatorCode: board.operatorCode,
            stationCode: board.stopCode,
            lineCode: board.lineCode,
            fareFallback: fare,
            headwayFallback: hw,
            crowdLabel: nil
        )

        let crowd = await densityTask
        var liveArrivals = await arrivalsTask

        if !liveArrivals.isEmpty {
            if let crowd {
                liveArrivals = liveArrivals.map {
                    ArrivalItemDTO(
                        routeCode: $0.routeCode,
                        operatorCode: $0.operatorCode,
                        destination: $0.destination,
                        etaMinutes: $0.etaMinutes,
                        scheduledTime: $0.scheduledTime,
                        headwayMinutes: $0.headwayMinutes,
                        crowdLevel: crowd,
                        fareIdr: $0.fareIdr,
                        isLive: true
                    )
                }
            }
            return ScheduleBoardDTO(
                presetId: board.presetId,
                modeIndex: board.modeIndex,
                totalModes: board.totalModes,
                activeLabel: board.activeLabel,
                operatorCode: board.operatorCode,
                operatorName: board.operatorName,
                accentHex: board.accentHex,
                lineCode: board.lineCode,
                stopCode: board.stopCode,
                stopName: board.stopName,
                direction: board.direction,
                arrivals: liveArrivals,
                updatedAtWib: board.updatedAtWib,
                dataSource: "Commute Data API Live"
            )
        }

        if let crowd {
            let updatedArrivals = board.arrivals.map {
                ArrivalItemDTO(
                    routeCode: $0.routeCode,
                    operatorCode: $0.operatorCode,
                    destination: $0.destination,
                    etaMinutes: $0.etaMinutes,
                    scheduledTime: $0.scheduledTime,
                    headwayMinutes: $0.headwayMinutes,
                    crowdLevel: crowd,
                    fareIdr: $0.fareIdr,
                    isLive: $0.isLive
                )
            }
            return ScheduleBoardDTO(
                presetId: board.presetId,
                modeIndex: board.modeIndex,
                totalModes: board.totalModes,
                activeLabel: board.activeLabel,
                operatorCode: board.operatorCode,
                operatorName: board.operatorName,
                accentHex: board.accentHex,
                lineCode: board.lineCode,
                stopCode: board.stopCode,
                stopName: board.stopName,
                direction: board.direction,
                arrivals: updatedArrivals,
                updatedAtWib: board.updatedAtWib,
                dataSource: "GTFS + Live Density API"
            )
        }

        return board
    }
}
