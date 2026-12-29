pub mod catalog;
pub mod estimator;
pub mod ffi;
pub mod models;
pub mod pack;
pub mod router;
pub mod tracker;

use std::collections::HashSet;
use std::sync::OnceLock;

use crate::catalog::{default_lines, default_stations, default_widget_presets, haversine_km};
use crate::estimator::{
    build_leg_vehicles, build_line_schedule_for_stop, build_live_fleet, build_schedule_board,
    build_station_schedule, now_wib,
};
use crate::models::{
    CombinedWidgetPayload, CostEntry, CostSummary, FleetModeStat, FleetWidgetPayload,
    RoutePriority, RoutePreset, RouteQueryResult, ScheduleBoard, Station, TransitLine,
    TransitOperator, VehiclePosition,
};
use crate::pack::transit_pack;
use crate::router::recommend_routes;
use crate::tracker::{CostTracker, TrackerError};

static CACHED_PRESETS: OnceLock<Vec<RoutePreset>> = OnceLock::new();
static CACHED_STATIONS: OnceLock<Vec<Station>> = OnceLock::new();
static CACHED_LINES: OnceLock<Vec<TransitLine>> = OnceLock::new();

pub fn cached_presets() -> &'static [RoutePreset] {
    CACHED_PRESETS.get_or_init(default_widget_presets)
}

pub fn cached_stations() -> &'static [Station] {
    CACHED_STATIONS.get_or_init(default_stations)
}

pub fn cached_lines() -> &'static [TransitLine] {
    CACHED_LINES.get_or_init(default_lines)
}

/// Base URL of the official Commute Data Platform API.
pub const COMMUTE_API_BASE_URL: &str = "https://api.commute.shiorilabs.id";

/// Realtime search across all Jabodetabek stations, halts, and routes.
pub fn search_stations(query: &str, operator_filter: Option<TransitOperator>) -> Vec<Station> {
    let q = query.trim().to_lowercase();
    cached_stations()
        .iter()
        .filter(|s| {
            if let Some(op) = operator_filter {
                if s.operator != op {
                    return false;
                }
            }
            if q.is_empty() {
                return true;
            }
            s.name.to_lowercase().contains(&q)
                || s.code.to_lowercase().contains(&q)
                || s.lines.iter().any(|l| l.to_lowercase().contains(&q))
        })
        .take(200)
        .cloned()
        .collect()
}

/// Live fleet positions for KRL, MRT, TransJakarta, JakLingko, and LRT.
pub fn get_live_vehicles(operator_filter: Option<TransitOperator>) -> Vec<VehiclePosition> {
    build_live_fleet(cached_stations(), cached_lines(), now_wib(), operator_filter)
}

/// Widget 1: Schedule & ETA board for the active transport preset (slideable).
pub fn get_schedule_board(mode_index: usize) -> ScheduleBoard {
    let presets = cached_presets();
    let wib = now_wib();
    build_schedule_board(presets, mode_index, wib, 6, "CommutePulse Rust Engine")
}

/// Full schedule & timetable for ANY station code or name in Jabodetabek.
pub fn get_station_schedule(station_query: &str) -> ScheduleBoard {
    let matches = search_stations(station_query, None);
    let station = matches
        .first()
        .unwrap_or_else(|| &cached_stations()[0]);
    build_station_schedule(station, cached_lines(), now_wib(), 8)
}

/// Dedicated full schedule for a SPECIFIC line at a SPECIFIC stop (e.g. D21 at St. Tj. Barat 2).
pub fn get_line_schedule(line_code: &str, stop_name: &str, stop_code: &str) -> ScheduleBoard {
    let lines = cached_lines();
    let wib = now_wib();
    let norm = |s: &str| s.trim().to_uppercase().replace(['.', ' ', '-'], "");
    let target = norm(line_code);
    if let Some(line) = lines.iter().find(|l| norm(&l.code) == target) {
        return build_line_schedule_for_stop(line, stop_name, stop_code, wib, 8);
    }
    let clean_code = line_code.split(':').last().unwrap_or(line_code);
    let target2 = norm(clean_code);
    if let Some(line) = lines.iter().find(|l| norm(&l.code) == target2) {
        return build_line_schedule_for_stop(line, stop_name, stop_code, wib, 8);
    }
    get_station_schedule(stop_name)
}

/// Widget 1 (Stop-First): Resolve `stop_query` (e.g. "St. Tanjung Barat", "MRT Fatmawati", "Pasar Minggu"),
/// discover every armada serving within 450m of that stop, and return the ScheduleBoard for `armada_idx`.
pub fn get_stop_schedule_board(stop_query: &str, armada_idx: usize) -> ScheduleBoard {
    let all_stops = cached_stations();
    let lines = cached_lines();
    let wib = now_wib();

    let norm = |s: &str| -> String {
        s.to_lowercase()
            .replace("bojong gede", "bojonggede")
            .replace("st.", "")
            .replace("stasiun", "")
            .replace("halte", "")
            .replace("terminal", "")
            .replace("term.", "")
            .replace("tj.", "tanjung")
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
    };

    let q_norm = norm(stop_query);
    let mut cands: Vec<(u32, &Station)> = all_stops
        .iter()
        .filter_map(|s| {
            let n = norm(&s.name);
            let rail = if matches!(s.operator, TransitOperator::Kci | TransitOperator::Mrtj | TransitOperator::Lrtjbdb) { 20 } else { 0 };
            if n == q_norm || s.code.eq_ignore_ascii_case(stop_query) {
                Some((100 + rail, s))
            } else if n.starts_with(&q_norm) {
                Some((70 + rail, s))
            } else if !q_norm.is_empty() && n.contains(&q_norm) {
                Some((50 + rail, s))
            } else {
                None
            }
        })
        .collect();
    cands.sort_by(|a, b| b.0.cmp(&a.0));

    let anchor = cands.first().map(|c| c.1).unwrap_or(&all_stops[0]);
    let mut seen: HashSet<(TransitOperator, String)> = HashSet::new();
    let mut stop_lines: Vec<(&TransitLine, &Station)> = Vec::new();

    for st in all_stops {
        if haversine_km(anchor.coord, st.coord) <= 0.45 {
            for lc in &st.lines {
                if let Some(ln) = lines.iter().find(|l| l.operator == st.operator && l.code.eq_ignore_ascii_case(lc)) {
                    if seen.insert((ln.operator, ln.code.to_uppercase())) {
                        stop_lines.push((ln, st));
                    }
                }
            }
        }
    }

    if stop_lines.is_empty() {
        return get_schedule_board(armada_idx);
    }

    let safe_idx = armada_idx % stop_lines.len();
    let (chosen_line, chosen_stop) = stop_lines[safe_idx];
    let mut board = build_line_schedule_for_stop(chosen_line, &anchor.name, &chosen_stop.code, wib, 4);
    board.mode_index = safe_idx;
    board.total_modes = stop_lines.len();
    board.active_label = format!("{} · {}", chosen_line.code, anchor.name);
    board
}

/// Widget 2: Compact summary + representative live vehicle positions across ALL Jakarta modes.
pub fn get_realtime_fleet_widget(max_vehicles: usize) -> FleetWidgetPayload {
    let wib = now_wib();
    let fleet = build_live_fleet(cached_stations(), cached_lines(), wib, None);
    let total_live = fleet.len();

    let ops = [
        TransitOperator::Kci,
        TransitOperator::Mrtj,
        TransitOperator::Tj,
        TransitOperator::Jaklingko,
        TransitOperator::Lrtjbdb,
    ];

    let mut by_operator = Vec::with_capacity(ops.len());
    for op in ops {
        let matching: Vec<&VehiclePosition> = fleet.iter().filter(|v| v.operator == op).collect();
        let sample = matching
            .first()
            .map(|v| v.status_text.clone())
            .unwrap_or_else(|| format!("{} aktif", op.short_code()));
        by_operator.push(FleetModeStat {
            operator_short: op.short_code().to_string(),
            operator_name: op.display_name().to_string(),
            accent_hex: op.accent_hex().to_string(),
            active_count: matching.len(),
            sample_status: sample,
        });
    }

    // Evenly sample vehicles across all operators so the widget map stays light (<30MB RAM)
    let cap = max_vehicles.clamp(10, 60);
    let mut sampled: Vec<VehiclePosition> = Vec::with_capacity(cap);
    let per_op = (cap / ops.len()).max(2);
    for op in ops {
        let mut op_list: Vec<&VehiclePosition> = fleet.iter().filter(|v| v.operator == op).collect();
        let step = (op_list.len() / per_op).max(1);
        for v in op_list.drain(..).step_by(step).take(per_op) {
            sampled.push(v.clone());
        }
    }

    let _ = transit_pack(); // ensure pack is initialized
    FleetWidgetPayload {
        total_live,
        by_operator,
        vehicles: sampled,
        updated_at_wib: wib.format("%H:%M WIB").to_string(),
    }
}

pub fn leg_vehicles_now(
    line_code: &str,
    line_name: &str,
    operator: TransitOperator,
    from_stop: &str,
    to_stop: &str,
    headway_min: u32,
    polyline: &[crate::models::Coordinate],
    units: usize,
) -> Vec<VehiclePosition> {
    build_leg_vehicles(
        line_code,
        line_name,
        operator,
        from_stop,
        to_stop,
        headway_min,
        polyline,
        now_wib(),
        units,
    )
}

/// Widget 2: Multi-modal route recommendations scored by Time, Cost, and Distance.
pub fn recommend_routes_now(
    from: &str,
    to: &str,
    priority: RoutePriority,
) -> RouteQueryResult {
    recommend_routes(from, to, priority, now_wib())
}

/// Widget 3: Combined view (Widget 1 schedule + Widget 2 top route/map + today's cost).
pub fn get_combined_widget(
    mode_index: usize,
    from: &str,
    to: &str,
    storage_path: &str,
) -> CombinedWidgetPayload {
    let wib = now_wib();
    let presets = cached_presets();
    let schedule = build_schedule_board(presets, mode_index, wib, 3, "CommutePulse Rust Engine");
    let routes = recommend_routes(from, to, RoutePriority::Balanced, wib);
    let mut recs = routes.recommendations;
    let top_route = if recs.is_empty() {
        None
    } else {
        Some(recs.remove(0))
    };

    let today_spend_idr = if storage_path.is_empty() {
        0
    } else {
        CostTracker::new(storage_path)
            .summary()
            .map(|s| s.today_idr)
            .unwrap_or(0)
    };

    let live_vehicles_count = build_live_fleet(cached_stations(), cached_lines(), wib, None).len();

    CombinedWidgetPayload {
        schedule,
        top_route,
        alternatives: recs,
        live_vehicles_count,
        today_spend_idr,
        updated_at_wib: wib.format("%H:%M WIB").to_string(),
    }
}

pub fn add_cost_entry(
    storage_path: &str,
    from_name: String,
    to_name: String,
    operators: Vec<TransitOperator>,
    route_summary: String,
    fare_idr: u32,
    duration_min: u32,
    distance_km: f64,
) -> Result<CostEntry, TrackerError> {
    CostTracker::new(storage_path).record_trip(
        from_name,
        to_name,
        operators,
        route_summary,
        fare_idr,
        duration_min,
        distance_km,
    )
}

pub fn get_cost_summary(storage_path: &str) -> Result<CostSummary, TrackerError> {
    CostTracker::new(storage_path).summary()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn widget1_slides_across_all_modes() {
        let b0 = get_schedule_board(0);
        let b1 = get_schedule_board(1);
        let b2 = get_schedule_board(2);
        let b3 = get_schedule_board(3);

        assert_eq!(b0.line_code, "D21");
        assert_eq!(b1.line_code, "JAK.95");
        assert_eq!(b2.line_code, "MRT");
        assert_eq!(b3.line_code, "B");
        assert!(!b0.full_day_times.is_empty());
    }

    #[test]
    fn graph_routes_tanjung_barat_to_fatmawati_uses_real_gtfs() {
        let res = recommend_routes_now("St Tanjung Barat", "MRT Fatmawati", RoutePriority::Balanced);
        assert!(!res.recommendations.is_empty());
        let first = &res.recommendations[0];
        assert!(first.legs[0].polyline.len() >= 10, "D21 must return real multi-point GTFS road geometry");
        assert!(first.title.contains("D21"), "Expected D21 direct, got {}", first.title);
    }

    #[test]
    fn graph_routes_bojong_gede_to_cipete_finds_jak95_and_d21() {
        let r1 = recommend_routes_now("Bojonggede", "MRT Cipete Raya", RoutePriority::Cheapest);
        assert!(r1.recommendations.len() >= 2);
        let titles: Vec<&str> = r1.recommendations.iter().map(|r| r.title.as_str()).collect();
        println!("Bojonggede -> Cipete options: {:?}", titles);
        assert!(titles.iter().any(|t| t.contains("JAK.95") || t.contains("D21")));
        let r2 = recommend_routes_now("Bekasi", "Bundaran HI", RoutePriority::Fastest);
        assert!(!r2.recommendations.is_empty());
    }

    #[test]
    fn live_fleet_tracks_all_modes() {
        let fleet = get_live_vehicles(None);
        assert!(fleet.len() >= 150);
        assert!(fleet.iter().any(|v| v.operator == TransitOperator::Kci));
        assert!(fleet.iter().any(|v| v.operator == TransitOperator::Mrtj));
        assert!(fleet.iter().any(|v| v.operator == TransitOperator::Tj));
        assert!(fleet.iter().any(|v| v.operator == TransitOperator::Jaklingko));
        assert!(fleet.iter().any(|v| v.operator == TransitOperator::Lrtjbdb));
    }

    #[test]
    fn benchmark_full_graph_speed() {
        use std::time::Instant;
        let _ = router::transit_graph();
        let _ = get_schedule_board(0);

        let iters = 200u32;
        let t0 = Instant::now();
        for _ in 0..iters {
            let r = recommend_routes_now("Bojonggede", "MRT Cipete Raya", RoutePriority::Balanced);
            assert!(!r.recommendations.is_empty());
        }
        let avg_us = t0.elapsed().as_secs_f64() * 1_000_000.0 / (iters as f64);
        println!("BENCH Full 7958-Stop GTFS+Rail Dijkstra avg: {:.2} us/call", avg_us);
        let limit_us = if cfg!(debug_assertions) { 35_000.0 } else { 12_000.0 };
        assert!(avg_us < limit_us, "avg_us={avg_us} exceeded limit={limit_us}");
    }

    #[test]
    fn widget1_stop_schedule_switches_armada_at_stop() {
        let s0 = get_stop_schedule_board("St. Tanjung Barat", 0);
        let s1 = get_stop_schedule_board("St. Tanjung Barat", 1);
        assert!(!s0.line_code.is_empty());
        assert!(s0.total_modes >= 2, "St. Tanjung Barat should expose multiple armada lines");
        assert!(!s0.arrivals.is_empty());
        assert_ne!(s0.line_code, s1.line_code, "Incrementing armada_idx should cycle armada at stop");
    }

    #[test]
    fn widget2_realtime_fleet_samples_all_jakarta_operators() {
        let payload = get_realtime_fleet_widget(28);
        assert!(payload.total_live >= 150, "Expected >=150 live fleet vehicles, got {}", payload.total_live);
        assert_eq!(payload.by_operator.len(), 5, "Expected KRL, MRT, TJ, JAK, LRT breakdown");
        assert!(!payload.vehicles.is_empty() && payload.vehicles.len() <= 30);
        assert!(payload.by_operator.iter().all(|stat| stat.active_count > 0));
    }
}
