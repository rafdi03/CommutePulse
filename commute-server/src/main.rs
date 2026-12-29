mod upstream;

use std::collections::HashSet;
use std::net::SocketAddr;
use std::sync::{Arc, RwLock};

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    response::Html,
    routing::get,
    Json, Router,
};
use commute_core::{
    add_cost_entry, cached_lines, cached_presets, cached_stations,
    catalog::haversine_km,
    estimator::{build_live_fleet, build_schedule_board, interpolate_polyline, now_wib},
    get_line_schedule, get_live_vehicles, get_realtime_fleet_widget, get_station_schedule,
    get_stop_schedule_board,
    models::{
        CombinedWidgetPayload, Coordinate, CostEntry, RoutePriority, Station, TransitOperator,
        VehiclePosition,
    },
    pack::transit_pack,
    recommend_routes_now,
    router::{recommend_routes, transit_graph},
    search_stations,
    tracker::{summarize_entries, CostTracker},
};
use serde::Deserialize;
use tower_http::cors::{Any, CorsLayer};
use upstream::{map_operator, ArmadaInfo, CommuteApiClient};

const DASHBOARD_HTML: &str = include_str!("index.html");
const WIDGETS_HTML: &str = include_str!("widgets.html");
const SCRIPTABLE_W1: &str = include_str!("../../scriptable/Widget1_JadwalSlide.js");
const SCRIPTABLE_W2: &str = include_str!("../../scriptable/Widget2_PetaRekomendasi.js");
const SCRIPTABLE_W3: &str = include_str!("../../scriptable/Widget3_Kombinasi.js");

struct AppState {
    cost_db_path: String,
    costs_cache: RwLock<Vec<CostEntry>>,
    api: CommuteApiClient,
}

#[derive(Deserialize)]
struct StationQuery {
    q: Option<String>,
    operator: Option<String>,
}

#[derive(Deserialize)]
struct VehicleQuery {
    operator: Option<String>,
}

#[derive(Deserialize)]
struct ScheduleQuery {
    mode: Option<usize>,
    station: Option<String>,
}

#[derive(Deserialize)]
struct StopWidgetQuery {
    stop: Option<String>,
    idx: Option<usize>,
}

#[derive(Deserialize)]
struct FleetWidgetQuery {
    limit: Option<usize>,
}

#[derive(Deserialize)]
struct StopArmadaQuery {
    q: Option<String>,
}

#[derive(Deserialize)]
struct ArmadaScheduleQuery {
    operator: Option<String>,
    line: Option<String>,
    stop: Option<String>,
    code: Option<String>,
}

#[derive(Deserialize)]
struct RecommendQuery {
    from: Option<String>,
    to: Option<String>,
    priority: Option<String>,
}

#[derive(Deserialize)]
struct CombinedQuery {
    mode: Option<usize>,
    from: Option<String>,
    to: Option<String>,
}

#[derive(Deserialize)]
struct CreateCostRequest {
    from_name: String,
    to_name: String,
    operators: Vec<TransitOperator>,
    route_summary: String,
    fare_idr: u32,
    duration_min: u32,
    distance_km: f64,
}

fn parse_operator(raw: Option<&str>) -> Option<TransitOperator> {
    match raw?.trim().to_uppercase().as_str() {
        "KCI" | "KRL" => Some(TransitOperator::Kci),
        "MRTJ" | "MRT" => Some(TransitOperator::Mrtj),
        "TJ" | "TRANSJAKARTA" => Some(TransitOperator::Tj),
        "JAK" | "JAKLINGKO" => Some(TransitOperator::Jaklingko),
        "LRTJ" => Some(TransitOperator::Lrtj),
        "LRT" | "LRTJBDB" => Some(TransitOperator::Lrtjbdb),
        _ => None,
    }
}

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let cost_db_path = std::env::var("COMMUTE_COST_DB")
        .unwrap_or_else(|_| "commute_costs.json".to_string());
    let port: u16 = std::env::var("PORT")
        .ok()
        .and_then(|p| p.parse().ok())
        .unwrap_or(8787);

    // Pre-warm full 7978-stop GTFS+Rail transit pack, graph & static caches at startup
    let _ = transit_pack();
    let _ = transit_graph();
    let _ = cached_presets();
    let _ = cached_stations();
    let _ = cached_lines();
    let initial_entries = CostTracker::new(&cost_db_path)
        .load_entries()
        .unwrap_or_default();

    let state = Arc::new(AppState {
        cost_db_path,
        costs_cache: RwLock::new(initial_entries),
        api: CommuteApiClient::new(),
    });

    // Background sync of ALL live stations & ALL operators/lines from Commute Data API
    let sync_state = state.clone();
    tokio::spawn(async move {
        let (st_count, line_count) = sync_state.api.sync_all_from_api().await;
        if st_count > 0 || line_count > 0 {
            println!(
                "  [Sync] Live Commute Data API aktif: {st_count} stasiun & {line_count} lin/armada dimuat!"
            );
        } else {
            println!("  [Sync] Mode katalog lokal aktif (fallback otomatis saat offline).");
        }
    });

    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    let app = Router::new()
        .route("/", get(dashboard))
        .route("/widgets", get(widgets_studio))
        .route("/api/scriptable/:id", get(export_scriptable))
        .route("/health", get(health))
        // Unified CommutePulse Engine Endpoints
        .route("/api/stations", get(stations))
        .route("/api/lines", get(lines))
        .route("/api/armada", get(list_armada))
        .route("/api/stop-armada", get(stop_armada))
        .route("/api/armada-schedule", get(armada_schedule))
        .route("/api/monitor/:operator/:line", get(monitor_armada))
        .route("/api/presets", get(presets))
        .route("/api/vehicles", get(vehicles))
        .route("/api/widget/schedule", get(widget_schedule))
        .route("/api/widget/stop-schedule", get(widget_stop_schedule))
        .route("/api/widget/fleet", get(widget_fleet))
        .route("/api/widget/recommend", get(widget_recommend))
        .route("/api/widget/combined", get(widget_combined))
        .route("/api/costs", get(list_costs).post(record_cost))
        // Live Station Inspector (aggregates timetable, density, exits, transfers, headway)
        .route("/api/station-live/:operator/:code", get(station_live_bundle))
        // ALL 15 Official Commute Data Platform API Endpoints (live + RAM cached)
        .route("/api/commute/operators", get(proxy_operators))
        .route("/api/commute/stations", get(proxy_stations))
        .route("/api/commute/stations/:operator", get(proxy_stations_op))
        .route("/api/commute/stations/:operator/:code", get(proxy_station_detail))
        .route("/api/commute/stations/:operator/:code/timetable", get(proxy_timetable))
        .route("/api/commute/stations/:operator/:code/timetable/grouped", get(proxy_timetable_grouped))
        .route("/api/commute/stations/:operator/:code/timetable/:line", get(proxy_timetable_line))
        .route("/api/commute/stations/:operator/:code/transfers", get(proxy_transfers))
        .route("/api/commute/stations/:operator/:code/exits", get(proxy_exits))
        .route("/api/commute/stations/:operator/:code/headway", get(proxy_headway))
        .route("/api/commute/stations/:operator/:code/density", get(proxy_density))
        .route("/api/commute/lines/:operator/:line", get(proxy_line_detail))
        .route("/api/commute/hubs", get(proxy_hubs))
        .route("/api/commute/hubs/:slug", get(proxy_hub_detail))
        .route("/api/commute/fares/:from/:to", get(proxy_fares))
        .layer(cors)
        .with_state(state);

    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    println!("CommutePulse Rust Server (15 Live Commute API + Full Graph) aktif!");
    println!("  Preview 3 Widget iPhone di Laptop : http://localhost:{port}/widgets");
    println!("  Buka UI & Google Maps di Browser  : http://localhost:{port}");

    let listener = tokio::net::TcpListener::bind(addr)
        .await
        .expect("failed to bind TCP listener");
    axum::serve(listener, app).await.expect("server error");
}

async fn dashboard() -> Html<String> {
    let gmaps_key = std::env::var("GOOGLE_MAPS_API_KEY").unwrap_or_default();
    let html = DASHBOARD_HTML.replace("__GOOGLE_MAPS_API_KEY__", &gmaps_key);
    Html(html)
}

async fn widgets_studio() -> Html<&'static str> {
    Html(WIDGETS_HTML)
}

#[derive(Deserialize)]
struct ScriptExportQuery {
    stop: Option<String>,
    idx: Option<usize>,
    from: Option<String>,
    to: Option<String>,
    theme: Option<String>,
    scale: Option<u32>,
}

async fn export_scriptable(
    Path(id): Path<u8>,
    Query(q): Query<ScriptExportQuery>,
) -> (StatusCode, [(&'static str, &'static str); 1], String) {
    let stop = q.stop.unwrap_or_else(|| "St. Tanjung Barat".into()).replace('"', "");
    let idx = q.idx.unwrap_or(0);
    let from = q.from.unwrap_or_else(|| "St. Tanjung Barat".into()).replace('"', "");
    let to = q.to.unwrap_or_else(|| "MRT Fatmawati".into()).replace('"', "");
    let theme = match q.theme.as_deref() {
        Some("cream" | "forest" | "glass") => q.theme.as_deref().unwrap(),
        _ => "oled",
    };
    let scale = q.scale.unwrap_or(100).clamp(85, 115);

    let body = match id {
        1 => SCRIPTABLE_W1.replace(
            r#"const DEFAULT_PARAM = "St. Tanjung Barat|0|oled|100";"#,
            &format!(r#"const DEFAULT_PARAM = "{stop}|{idx}|{theme}|{scale}";"#),
        ),
        2 => SCRIPTABLE_W2.replace(
            r#"const DEFAULT_PARAM = "oled|100";"#,
            &format!(r#"const DEFAULT_PARAM = "{theme}|{scale}";"#),
        ),
        _ => SCRIPTABLE_W3.replace(
            r#"const DEFAULT_PARAM = "St. Tanjung Barat|0|St. Tanjung Barat|MRT Fatmawati|oled|100";"#,
            &format!(r#"const DEFAULT_PARAM = "{stop}|{idx}|{from}|{to}|{theme}|{scale}";"#),
        ),
    };
    (StatusCode::OK, [("Content-Type", "application/javascript; charset=utf-8")], body)
}

async fn health(State(state): State<Arc<AppState>>) -> Json<serde_json::Value> {
    let synced = state.api.get_synced_stations().len();
    Json(serde_json::json!({
        "status": "ok",
        "service": "CommutePulse Rust Server",
        "local_stations": cached_stations().len(),
        "live_api_stations": synced,
        "lines": cached_lines().len(),
        "live_vehicles": get_live_vehicles(None).len(),
        "upstream_api": commute_core::COMMUTE_API_BASE_URL
    }))
}

async fn stations(
    State(state): State<Arc<AppState>>,
    Query(q): Query<StationQuery>,
) -> Json<serde_json::Value> {
    let op = parse_operator(q.operator.as_deref());
    let raw_q = q.q.as_deref().unwrap_or("").trim().to_lowercase();
    let query_str = raw_q
        .replace("bojong gede", "bojonggede")
        .replace("st.", "")
        .replace("stasiun", "")
        .replace("halte", "")
        .replace("tj.", "tanjung")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ");

    let mut merged: Vec<Station> = if query_str.is_empty() {
        // Initial boot: return all major Rail/MRT/LRT + key BRT hubs (fast <30KB response)
        cached_stations()
            .iter()
            .filter(|s| {
                if let Some(filter_op) = op {
                    if s.operator != filter_op {
                        return false;
                    }
                }
                matches!(
                    s.operator,
                    TransitOperator::Kci
                        | TransitOperator::Mrtj
                        | TransitOperator::Lrtj
                        | TransitOperator::Lrtjbdb
                ) || s.lines.len() >= 3
            })
            .take(180)
            .cloned()
            .collect()
    } else {
        search_stations(&query_str, op)
    };

    let mut seen: HashSet<String> = merged
        .iter()
        .map(|s| format!("{}:{}", s.operator_short, s.name.to_lowercase()))
        .collect();

    if merged.len() < 30 {
        for s in state.api.get_synced_stations() {
            if let Some(filter_op) = op {
                if s.operator != filter_op {
                    continue;
                }
            }
            let key = format!("{}:{}", s.operator_short, s.name.to_lowercase());
            if seen.contains(&key) {
                continue;
            }
            let matches = query_str.is_empty()
                || s.name.to_lowercase().contains(&query_str)
                || s.code.to_lowercase().contains(&query_str)
                || s.lines.iter().any(|l| l.to_lowercase().contains(&query_str));
            if matches {
                seen.insert(key);
                merged.push(s);
                if merged.len() >= 40 {
                    break;
                }
            }
        }
    }

    Json(serde_json::json!({ "count": merged.len(), "stations": merged }))
}

async fn lines() -> Json<serde_json::Value> {
    let all = cached_lines();
    Json(serde_json::json!({ "count": all.len(), "lines": all }))
}

fn norm_line_key(op_short: &str, code: &str) -> String {
    let c = code.trim().to_uppercase().replace(['.', ' ', '-'], "");
    let c_alias = match (op_short, c.as_str()) {
        ("MRT", "M") => "MRT",
        _ => c.as_str(),
    };
    format!("{op_short}:{c_alias}")
}

/// Unified Armada / Line Directory merging ALL 241 official GTFS TransJakarta + JakLingko lines
/// + ALL 10 Rail lines + any extra Commute Data API lines (e.g. APCGK).
async fn list_armada(
    State(state): State<Arc<AppState>>,
    Query(q): Query<StationQuery>,
) -> Json<serde_json::Value> {
    let op_filter = q.operator.as_deref().map(|s| s.trim().to_uppercase());
    let query = q.q.as_deref().unwrap_or("").trim().to_lowercase();

    let mut result: Vec<ArmadaInfo> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();

    // 1. Official GTFS + Rail Pack lines (all 251 unique lines with verified shapes!)
    for l in cached_lines() {
        let op_code = match l.operator {
            TransitOperator::Kci => "KCI",
            TransitOperator::Mrtj => "MRTJ",
            TransitOperator::Tj => "TJ",
            TransitOperator::Jaklingko => "JAKLINGKO",
            TransitOperator::Lrtj => "LRTJ",
            TransitOperator::Lrtjbdb => "LRTJBDB",
        };
        let key = norm_line_key(l.operator.short_code(), &l.code);
        if seen.insert(key) {
            result.push(ArmadaInfo {
                operator_code: op_code.into(),
                operator_name: l.operator.display_name().into(),
                operator_short: l.operator.short_code().into(),
                line_code: l.code.clone(),
                line_name: l.name.clone(),
                accent_hex: l.operator.accent_hex().into(),
                source: if matches!(l.operator, TransitOperator::Tj | TransitOperator::Jaklingko) {
                    "GTFS Resmi TransJakarta".into()
                } else {
                    "Commute Data API".into()
                },
                station_count: l.station_codes.len(),
            });
        }
    }

    // 2. Merge any additional lines from live Commute Data API (e.g. Kalayang Bandara)
    for item in state.api.get_synced_armada() {
        let key = norm_line_key(&item.operator_short, &item.line_code);
        if seen.insert(key) {
            result.push(item);
        }
    }

    let filtered: Vec<ArmadaInfo> = result
        .into_iter()
        .filter(|a| {
            if let Some(ref f) = op_filter {
                if !f.is_empty() && f != "ALL" && a.operator_code != *f && a.operator_short != *f {
                    return false;
                }
            }
            if query.is_empty() {
                return true;
            }
            let q_clean = query.replace('.', "");
            a.line_code.to_lowercase().contains(&query)
                || a.line_code.to_lowercase().replace('.', "").contains(&q_clean)
                || a.line_name.to_lowercase().contains(&query)
                || a.operator_name.to_lowercase().contains(&query)
                || a.operator_code.to_lowercase().contains(&query)
        })
        .collect();

    Json(serde_json::json!({
        "count": filtered.len(),
        "live_api_lines": state.api.get_synced_armada().len(),
        "armada": filtered
    }))
}

/// Live monitoring for ANY selected armada/line across ALL of Jakarta:
/// Uses EXACT official GTFS `shapes.txt` + Rail topologies from `transit_pack()` first
/// (microsecond speed, zero OSRM detour), falling back to live Commute Data API if needed.
async fn monitor_armada(
    State(state): State<Arc<AppState>>,
    Path((operator_raw, line_raw)): Path<(String, String)>,
) -> Json<serde_json::Value> {
    let op_code = operator_raw.to_uppercase();
    let op = map_operator(&op_code);
    let wib = now_wib();

    let mut line_name = format!("{} {}", op.display_name(), line_raw);
    let mut accent = op.accent_hex().to_string();
    let mut stops: Vec<Station> = Vec::new();
    let mut polyline: Vec<Coordinate> = Vec::new();
    let mut source = "GTFS Resmi TransJakarta";

    let target_norm = line_raw.trim().to_uppercase().replace(['.', ' ', '-'], "");
    let pack = transit_pack();
    let matched_trips: Vec<_> = pack
        .lines
        .iter()
        .filter(|l| {
            let l_op = l.operator();
            let same_op = l_op == op || (op == TransitOperator::Tj && l_op == TransitOperator::Jaklingko);
            let l_norm = l.code.to_uppercase().replace(['.', ' ', '-'], "");
            let alias_match = (op == TransitOperator::Mrtj && target_norm == "M" && l_norm == "MRT")
                || (op == TransitOperator::Mrtj && target_norm == "NS" && l_norm == "MRT");
            same_op && (l_norm == target_norm || alias_match)
        })
        .collect();

    if let Some(first_trip) = matched_trips.first() {
        line_name = first_trip.name.clone();
        accent = first_trip.operator().accent_hex().to_string();
        if !matches!(first_trip.operator(), TransitOperator::Tj | TransitOperator::Jaklingko) {
            source = "Commute Data API Rail";
        }
        // Build polyline from the primary trip's exact official `shapes.txt` curve
        polyline = first_trip.full_shape();

        // Gather all ordered stops across directional trips (deduped by code)
        let stop_map: std::collections::HashMap<&str, &commute_core::pack::PackStop> = pack
            .stops
            .iter()
            .map(|s| (s.code.as_str(), s))
            .collect();
        let mut seen_stop = HashSet::new();
        for trip in &matched_trips {
            for sc in &trip.stops {
                if seen_stop.insert(sc.as_str()) {
                    if let Some(ps) = stop_map.get(sc.as_str()) {
                        stops.push(Station {
                            code: ps.code.clone(),
                            name: ps.name.clone(),
                            operator: ps.operator,
                            operator_short: ps.operator.short_code().to_string(),
                            accent_hex: accent.clone(),
                            lines: vec![first_trip.code.clone()],
                            coord: ps.coord,
                            hub_slug: None,
                        });
                    }
                }
            }
        }
    }

    // Fallback to live Commute Data API `/lines/{operator}/{lineCode}` for lines outside the pack (e.g. APCGK:KLB)
    if stops.len() < 2 {
        if let Ok(val) = state.api.line_detail(&op_code, &line_raw).await {
            let root = val.get("data").unwrap_or(&val);
            let line_meta = root.get("line").unwrap_or(root);
            if let Some(n) = line_meta.get("name").and_then(|v| v.as_str()) {
                line_name = n.to_string();
            }
            let synced_by_code: std::collections::HashMap<String, Coordinate> = state
                .api
                .get_synced_stations()
                .into_iter()
                .map(|s| (s.code.to_uppercase(), s.coord))
                .collect();
            let seg_stations: Vec<&serde_json::Value> = if let Some(segs) = root.get("segments").and_then(|v| v.as_array()) {
                segs.iter()
                    .filter_map(|seg| seg.get("stations").and_then(|s| s.as_array()))
                    .flat_map(|arr| arr.iter())
                    .collect()
            } else {
                Vec::new()
            };
            for item in seg_stations {
                let Some(code) = item.get("code").and_then(|v| v.as_str()) else { continue };
                let name = item.get("name").and_then(|v| v.as_str()).unwrap_or(code);
                if let Some(&coord) = synced_by_code.get(&code.to_uppercase()) {
                    polyline.push(coord);
                    stops.push(Station {
                        code: code.to_string(),
                        name: name.to_string(),
                        operator: op,
                        operator_short: op.short_code().to_string(),
                        accent_hex: accent.clone(),
                        lines: vec![line_raw.clone()],
                        coord,
                        hub_slug: None,
                    });
                }
            }
            if stops.len() >= 2 {
                source = "Commute Data API Live";
            }
        }
    }

    // Spawn 4 live tracked vehicles moving strictly along the exact official polyline
    let mut vehicles: Vec<VehiclePosition> = Vec::new();
    if polyline.len() >= 2 && stops.len() >= 2 {
        let secs = (wib.timestamp().rem_euclid(86_400)) as f64;
        let cycle = ((stops.len() as f64) * 95.0).max(360.0);
        let speed = match op {
            TransitOperator::Kci => 42,
            TransitOperator::Mrtj => 40,
            TransitOperator::Lrtjbdb | TransitOperator::Lrtj => 44,
            TransitOperator::Tj => 22,
            TransitOperator::Jaklingko => 18,
        };
        let label = if line_raw.to_uppercase().starts_with(op.short_code()) {
            line_raw.clone()
        } else {
            format!("{} {}", op.short_code(), line_raw)
        };

        for idx in 0..4usize {
            let reverse = idx % 2 == 1;
            let raw_t = ((secs + (idx as f64) * (cycle / 4.0)) % cycle) / cycle;
            let t = if reverse { 1.0 - raw_t } else { raw_t };
            let coord = interpolate_polyline(&polyline, t);
            let stop_pos = (t * ((stops.len() - 1) as f64)).round() as usize;
            let next_idx = if !reverse {
                (stop_pos + 1).min(stops.len() - 1)
            } else {
                stop_pos.saturating_sub(1)
            };
            let prev_st = &stops[stop_pos.min(stops.len() - 1)];
            let next_st = &stops[next_idx];
            let eta = ((idx as u32 % 4) + 2).min(9);

            vehicles.push(VehiclePosition {
                vehicle_id: format!("{}-{}-{:02}", op.short_code(), line_raw.to_uppercase(), idx + 1),
                route_code: line_raw.clone(),
                line_name: line_name.clone(),
                operator: op,
                operator_short: op.short_code().to_string(),
                accent_hex: accent.clone(),
                current_coord: coord,
                prev_stop_name: prev_st.name.clone(),
                next_stop_name: next_st.name.clone(),
                eta_next_stop_min: eta,
                speed_kmh: speed,
                progress_ratio: (t * 100.0).round() / 100.0,
                status_text: format!("{label} menuju {} ({eta} mnt)", next_st.name),
            });
        }
    }

    Json(serde_json::json!({
        "operator_code": op_code,
        "operator_short": op.short_code(),
        "line_code": line_raw,
        "line_name": line_name,
        "accent_hex": accent,
        "source": source,
        "stations": stops,
        "polyline": polyline,
        "vehicles": vehicles,
        "updated_at_wib": wib.format("%H:%M:%S WIB").to_string()
    }))
}

async fn presets() -> Json<serde_json::Value> {
    Json(serde_json::json!({ "presets": cached_presets() }))
}

async fn vehicles(Query(q): Query<VehicleQuery>) -> Json<serde_json::Value> {
    let op = parse_operator(q.operator.as_deref());
    let fleet = get_live_vehicles(op);
    Json(serde_json::json!({
        "count": fleet.len(),
        "updated_at_wib": now_wib().format("%H:%M:%S WIB").to_string(),
        "vehicles": fleet
    }))
}

async fn widget_schedule(Query(q): Query<ScheduleQuery>) -> Json<serde_json::Value> {
    if let Some(st) = q.station.as_deref().filter(|s| !s.trim().is_empty()) {
        let board = get_station_schedule(st);
        return Json(serde_json::to_value(board).unwrap());
    }
    let board = commute_core::get_schedule_board(q.mode.unwrap_or(0));
    Json(serde_json::to_value(board).unwrap())
}

async fn widget_stop_schedule(Query(q): Query<StopWidgetQuery>) -> Json<serde_json::Value> {
    let stop = q.stop.unwrap_or_else(|| "St. Tanjung Barat".to_string());
    let board = get_stop_schedule_board(&stop, q.idx.unwrap_or(0));
    Json(serde_json::to_value(board).unwrap())
}

async fn widget_fleet(Query(q): Query<FleetWidgetQuery>) -> Json<serde_json::Value> {
    let payload = get_realtime_fleet_widget(q.limit.unwrap_or(28));
    Json(serde_json::to_value(payload).unwrap())
}

async fn widget_recommend(Query(q): Query<RecommendQuery>) -> Json<serde_json::Value> {
    let from = q.from.unwrap_or_else(|| "St Tanjung Barat".to_string());
    let to = q.to.unwrap_or_else(|| "MRT Fatmawati".to_string());
    let prio = match q.priority.as_deref() {
        Some("fastest") => RoutePriority::Fastest,
        Some("cheapest") => RoutePriority::Cheapest,
        Some("shortest") => RoutePriority::Shortest,
        _ => RoutePriority::Balanced,
    };
    let result = recommend_routes_now(&from, &to, prio);
    Json(serde_json::to_value(result).unwrap())
}

/// Given any stop/station name (e.g. "Tanjung Barat", "MRT Fatmawati", "Pasar Minggu"),
/// return ALL armada/lines serving that stop & nearby intermodal siblings (<450m).
async fn stop_armada(
    State(state): State<Arc<AppState>>,
    Query(q): Query<StopArmadaQuery>,
) -> Json<serde_json::Value> {
    let query_raw = q.q.as_deref().unwrap_or("Tanjung Barat").trim().to_lowercase();
    let normalize_stop = |s: &str| -> String {
        s.to_lowercase()
            .replace("bojong gede", "bojonggede")
            .replace("st.", "")
            .replace("stasiun", "")
            .replace("halte", "")
            .replace("jaklingko", "")
            .replace("terminal", "")
            .replace("term.", "")
            .replace("tj.", "tanjung")
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
    };

    let q_norm = normalize_stop(&query_raw);
    let all_pool = cached_stations();

    // Prefer Rail/MRT stops first, then exact/prefix name matches
    let mut candidates: Vec<(u32, &Station)> = all_pool
        .iter()
        .filter_map(|s| {
            let n = normalize_stop(&s.name);
            let rail = if matches!(s.operator, TransitOperator::Kci | TransitOperator::Mrtj | TransitOperator::Lrtjbdb) { 20 } else { 0 };
            if n == q_norm || s.code.eq_ignore_ascii_case(&query_raw) {
                Some((100 + rail, s))
            } else if n.starts_with(&q_norm) {
                Some((70 + rail, s))
            } else if n.contains(&q_norm) {
                Some((50 + rail, s))
            } else {
                None
            }
        })
        .collect();
    candidates.sort_by(|a, b| b.0.cmp(&a.0));

    let anchor = candidates.first().map(|c| c.1).unwrap_or(&all_pool[0]);

    // Expand to all co-located stops/stations within 450m
    let nearby: Vec<&Station> = all_pool
        .iter()
        .filter(|s| haversine_km(anchor.coord, s.coord) <= 0.45)
        .collect();

    let armada_catalog = state.api.get_synced_armada();
    let local_lines = cached_lines();

    let mut seen: HashSet<String> = HashSet::new();
    let mut armada_options: Vec<serde_json::Value> = Vec::new();

    for st in &nearby {
        let op_code = match st.operator {
            TransitOperator::Kci => "KCI",
            TransitOperator::Mrtj => "MRTJ",
            TransitOperator::Tj => "TJ",
            TransitOperator::Jaklingko => "JAKLINGKO",
            TransitOperator::Lrtj => "LRTJ",
            TransitOperator::Lrtjbdb => "LRTJBDB",
        };
        for raw_line in &st.lines {
            let clean_line = raw_line.split(':').last().unwrap_or(raw_line).to_string();
            let line_op = if raw_line.contains(':') {
                raw_line.split(':').next().unwrap_or(op_code).to_uppercase()
            } else {
                op_code.to_string()
            };
            let parsed_op = map_operator(&line_op);
            let key = norm_line_key(parsed_op.short_code(), &clean_line);
            if !seen.insert(key) {
                continue;
            }
            let line_name = local_lines
                .iter()
                .find(|l| l.operator == parsed_op && l.code.eq_ignore_ascii_case(&clean_line))
                .map(|l| l.name.clone())
                .or_else(|| {
                    armada_catalog
                        .iter()
                        .find(|a| a.operator_code == line_op && a.line_code.eq_ignore_ascii_case(&clean_line))
                        .map(|a| a.line_name.clone())
                })
                .unwrap_or_else(|| format!("{} {}", parsed_op.display_name(), clean_line));

            armada_options.push(serde_json::json!({
                "operator_code": line_op,
                "operator_short": parsed_op.short_code(),
                "operator_name": parsed_op.display_name(),
                "line_code": clean_line,
                "line_name": line_name,
                "accent_hex": parsed_op.accent_hex(),
                "station_code": st.code,
                "stop_name": st.name
            }));
        }
    }

    Json(serde_json::json!({
        "query": q.q.unwrap_or_default(),
        "stop_name": anchor.name,
        "stop_code": anchor.code,
        "coord": anchor.coord,
        "count": armada_options.len(),
        "armada": armada_options
    }))
}

/// Detailed schedule for ONE specific armada at ONE specific stop/station.
async fn armada_schedule(
    State(state): State<Arc<AppState>>,
    Query(q): Query<ArmadaScheduleQuery>,
) -> Json<serde_json::Value> {
    let op_code = q.operator.unwrap_or_else(|| "TJ".into()).to_uppercase();
    let line_code = q.line.unwrap_or_else(|| "D21".into());
    let stop_name = q.stop.unwrap_or_else(|| "Halte St. Tanjung Barat".into());
    let stop_code = q.code.unwrap_or_else(|| "TNT".into());

    let mut board = get_line_schedule(&line_code, &stop_name, &stop_code);

    // Enrich line_code/operator if user picked an upstream Commute API line (e.g. KCI:B, MRTJ:M, TJ:6H)
    let op = map_operator(&op_code);
    board.operator = op;
    board.operator_name = op.display_name().into();
    board.accent_hex = op.accent_hex().into();
    board.line_code = line_code.clone();
    board.stop_name = stop_name.clone();
    board.stop_code = stop_code.clone();

    if let Some(arm) = state
        .api
        .get_synced_armada()
        .into_iter()
        .find(|a| a.operator_code == op_code && a.line_code.eq_ignore_ascii_case(&line_code))
    {
        board.direction = arm.line_name;
    }

    // Try live upstream timetable for this exact station & line
    let live_res = state
        .api
        .station_timetable_line(&op_code, &stop_code, &line_code)
        .await;
    let live_data = live_res.ok();

    Json(serde_json::json!({
        "board": board,
        "live_timetable": live_data,
        "source": if live_data.is_some() { "Commute Data API Live" } else { "CommutePulse Schedule Engine" }
    }))
}

async fn widget_combined(
    State(state): State<Arc<AppState>>,
    Query(q): Query<CombinedQuery>,
) -> Json<serde_json::Value> {
    let from = q.from.unwrap_or_else(|| "St Tanjung Barat".to_string());
    let to = q.to.unwrap_or_else(|| "MRT Fatmawati".to_string());
    let wib = now_wib();
    let schedule = build_schedule_board(
        cached_presets(),
        q.mode.unwrap_or(0),
        wib,
        3,
        "CommutePulse Rust Engine",
    );
    let mut recs = recommend_routes(&from, &to, RoutePriority::Balanced, wib).recommendations;
    let top_route = if recs.is_empty() { None } else { Some(recs.remove(0)) };

    let today_spend_idr = state
        .costs_cache
        .read()
        .map(|entries| summarize_entries(&entries).today_idr)
        .unwrap_or(0);

    let live_vehicles_count = build_live_fleet(cached_stations(), cached_lines(), wib, None).len();

    let payload = CombinedWidgetPayload {
        schedule,
        top_route,
        alternatives: recs,
        live_vehicles_count,
        today_spend_idr,
        updated_at_wib: wib.format("%H:%M WIB").to_string(),
    };
    Json(serde_json::to_value(payload).unwrap())
}

async fn list_costs(State(state): State<Arc<AppState>>) -> Json<serde_json::Value> {
    let entries = state.costs_cache.read().expect("lock poisoned");
    let summary = summarize_entries(&entries);
    Json(serde_json::to_value(summary).unwrap())
}

async fn record_cost(
    State(state): State<Arc<AppState>>,
    Json(req): Json<CreateCostRequest>,
) -> Result<(StatusCode, Json<serde_json::Value>), (StatusCode, String)> {
    let entry = add_cost_entry(
        &state.cost_db_path,
        req.from_name,
        req.to_name,
        req.operators,
        req.route_summary,
        req.fare_idr,
        req.duration_min,
        req.distance_km,
    )
    .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;

    if let Ok(mut cache) = state.costs_cache.write() {
        cache.insert(0, entry.clone());
    }
    Ok((StatusCode::CREATED, Json(serde_json::to_value(entry).unwrap())))
}

/// Live Station Inspector: fetches detail, grouped timetable, transfers, exits, headway, and density in parallel.
async fn station_live_bundle(
    State(state): State<Arc<AppState>>,
    Path((operator, code)): Path<(String, String)>,
) -> Json<serde_json::Value> {
    let op = operator.to_uppercase();
    let cd = code.to_uppercase();
    let (detail, timetable, transfers, exits, headway, density) = tokio::join!(
        state.api.station_detail(&op, &cd),
        state.api.station_timetable_grouped(&op, &cd),
        state.api.station_transfers(&op, &cd),
        state.api.station_exits(&op, &cd),
        state.api.station_headway(&op, &cd),
        state.api.station_density(&op, &cd),
    );
    Json(serde_json::json!({
        "operator": op,
        "station_code": cd,
        "live_api_connected": detail.is_ok() || timetable.is_ok(),
        "detail": detail.ok(),
        "timetable_grouped": timetable.ok(),
        "transfers": transfers.ok(),
        "exits": exits.ok(),
        "headway": headway.ok(),
        "density": density.ok(),
        "fallback_schedule": get_station_schedule(&cd)
    }))
}

fn upstream_res(res: Result<serde_json::Value, String>) -> (StatusCode, Json<serde_json::Value>) {
    match res {
        Ok(v) => (StatusCode::OK, Json(v)),
        Err(e) => (
            StatusCode::BAD_GATEWAY,
            Json(serde_json::json!({ "error": e, "upstream": commute_core::COMMUTE_API_BASE_URL })),
        ),
    }
}

async fn proxy_operators(State(s): State<Arc<AppState>>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.operators().await)
}
async fn proxy_stations(State(s): State<Arc<AppState>>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.stations().await)
}
async fn proxy_stations_op(State(s): State<Arc<AppState>>, Path(op): Path<String>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.stations_by_operator(&op).await)
}
async fn proxy_station_detail(State(s): State<Arc<AppState>>, Path((op, code)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_detail(&op, &code).await)
}
async fn proxy_timetable(State(s): State<Arc<AppState>>, Path((op, code)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_timetable(&op, &code).await)
}
async fn proxy_timetable_grouped(State(s): State<Arc<AppState>>, Path((op, code)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_timetable_grouped(&op, &code).await)
}
async fn proxy_timetable_line(State(s): State<Arc<AppState>>, Path((op, code, line)): Path<(String, String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_timetable_line(&op, &code, &line).await)
}
async fn proxy_transfers(State(s): State<Arc<AppState>>, Path((op, code)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_transfers(&op, &code).await)
}
async fn proxy_exits(State(s): State<Arc<AppState>>, Path((op, code)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_exits(&op, &code).await)
}
async fn proxy_headway(State(s): State<Arc<AppState>>, Path((op, code)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_headway(&op, &code).await)
}
async fn proxy_density(State(s): State<Arc<AppState>>, Path((op, code)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.station_density(&op, &code).await)
}
async fn proxy_line_detail(State(s): State<Arc<AppState>>, Path((op, line)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.line_detail(&op, &line).await)
}
async fn proxy_hubs(State(s): State<Arc<AppState>>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.hubs().await)
}
async fn proxy_hub_detail(State(s): State<Arc<AppState>>, Path(slug): Path<String>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.hub_detail(&slug).await)
}
async fn proxy_fares(State(s): State<Arc<AppState>>, Path((from, to)): Path<(String, String)>) -> (StatusCode, Json<serde_json::Value>) {
    upstream_res(s.api.fares(&from, &to).await)
}
