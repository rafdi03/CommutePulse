use std::ffi::{CStr, CString};
use std::os::raw::c_char;

use crate::models::{RoutePriority, TransitOperator};
use crate::{
    add_cost_entry, get_combined_widget, get_cost_summary, get_live_vehicles,
    get_realtime_fleet_widget, get_schedule_board, get_station_schedule, get_stop_schedule_board,
    recommend_routes_now, search_stations,
};

fn cstr_to_str<'a>(ptr: *const c_char) -> &'a str {
    if ptr.is_null() {
        return "";
    }
    unsafe { CStr::from_ptr(ptr).to_str().unwrap_or("") }
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s).unwrap_or_else(|_| CString::new("{}").unwrap()).into_raw()
}

/// Free a string previously returned by any `commute_*` FFI function.
#[no_mangle]
pub extern "C" fn commute_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

/// Widget 1: Get arrival schedule JSON for a given slide index (0=D21, 1=JAK95, 2=MRT, 3=KRL).
#[no_mangle]
pub extern "C" fn commute_get_schedule_json(mode_index: usize) -> *mut c_char {
    let board = get_schedule_board(mode_index);
    to_c_string(serde_json::to_string(&board).unwrap_or_else(|_| "{}".into()))
}

/// Widget 2: Get multi-modal route recommendations JSON scored by Time, Cost, and Distance.
#[no_mangle]
pub extern "C" fn commute_recommend_routes_json(
    from: *const c_char,
    to: *const c_char,
    priority: *const c_char,
) -> *mut c_char {
    let prio = match cstr_to_str(priority) {
        "fastest" => RoutePriority::Fastest,
        "cheapest" => RoutePriority::Cheapest,
        "shortest" => RoutePriority::Shortest,
        _ => RoutePriority::Balanced,
    };
    let result = recommend_routes_now(cstr_to_str(from), cstr_to_str(to), prio);
    to_c_string(serde_json::to_string(&result).unwrap_or_else(|_| "{}".into()))
}

/// Widget 3: Get combined Widget 1 + Widget 2 + today's spend JSON.
#[no_mangle]
pub extern "C" fn commute_get_combined_json(
    mode_index: usize,
    from: *const c_char,
    to: *const c_char,
    storage_path: *const c_char,
) -> *mut c_char {
    let payload = get_combined_widget(
        mode_index,
        cstr_to_str(from),
        cstr_to_str(to),
        cstr_to_str(storage_path),
    );
    to_c_string(serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into()))
}

/// Cost Tracker: Record a trip and return the created CostEntry JSON.
#[no_mangle]
pub extern "C" fn commute_record_cost_json(
    storage_path: *const c_char,
    from_name: *const c_char,
    to_name: *const c_char,
    operator_code: *const c_char,
    route_summary: *const c_char,
    fare_idr: u32,
    duration_min: u32,
    distance_km: f64,
) -> *mut c_char {
    let op = match cstr_to_str(operator_code).to_uppercase().as_str() {
        "KCI" | "KRL" => TransitOperator::Kci,
        "MRTJ" | "MRT" => TransitOperator::Mrtj,
        "JAK" | "JAKLINGKO" => TransitOperator::Jaklingko,
        "LRTJ" => TransitOperator::Lrtj,
        "LRT" | "LRTJBDB" => TransitOperator::Lrtjbdb,
        _ => TransitOperator::Tj,
    };
    let res = add_cost_entry(
        cstr_to_str(storage_path),
        cstr_to_str(from_name).to_string(),
        cstr_to_str(to_name).to_string(),
        vec![op],
        cstr_to_str(route_summary).to_string(),
        fare_idr,
        duration_min,
        distance_km,
    );
    let json = match res {
        Ok(entry) => serde_json::to_string(&entry).unwrap_or_else(|_| "{}".into()),
        Err(e) => format!(r#"{{"error":"{}"}}"#, e),
    };
    to_c_string(json)
}

/// Cost Tracker: Get daily/weekly/monthly summary JSON.
#[no_mangle]
pub extern "C" fn commute_get_cost_summary_json(storage_path: *const c_char) -> *mut c_char {
    let json = match get_cost_summary(cstr_to_str(storage_path)) {
        Ok(s) => serde_json::to_string(&s).unwrap_or_else(|_| "{}".into()),
        Err(e) => format!(r#"{{"error":"{}"}}"#, e),
    };
    to_c_string(json)
}

/// Realtime search across all Jabodetabek stations/halts.
#[no_mangle]
pub extern "C" fn commute_search_stations_json(query: *const c_char) -> *mut c_char {
    let list = search_stations(cstr_to_str(query), None);
    to_c_string(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()))
}

/// Schedule & full-day timetable for any station.
#[no_mangle]
pub extern "C" fn commute_get_station_schedule_json(station_query: *const c_char) -> *mut c_char {
    let board = get_station_schedule(cstr_to_str(station_query));
    to_c_string(serde_json::to_string(&board).unwrap_or_else(|_| "{}".into()))
}

/// Live fleet vehicle positions across KRL, MRT, TJ, JakLingko, and LRT.
#[no_mangle]
pub extern "C" fn commute_get_vehicles_json() -> *mut c_char {
    let fleet = get_live_vehicles(None);
    to_c_string(serde_json::to_string(&fleet).unwrap_or_else(|_| "[]".into()))
}

/// Widget 1 (Stop-First): Schedule for `armada_idx` among all lines serving `stop_query`.
#[no_mangle]
pub extern "C" fn commute_get_stop_schedule_json(
    stop_query: *const c_char,
    armada_idx: usize,
) -> *mut c_char {
    let board = get_stop_schedule_board(cstr_to_str(stop_query), armada_idx);
    to_c_string(serde_json::to_string(&board).unwrap_or_else(|_| "{}".into()))
}

/// Widget 2: Compact realtime multi-mode fleet payload for WidgetKit (<30MB RAM).
#[no_mangle]
pub extern "C" fn commute_get_fleet_widget_json(max_vehicles: usize) -> *mut c_char {
    let payload = get_realtime_fleet_widget(max_vehicles);
    to_c_string(serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into()))
}
