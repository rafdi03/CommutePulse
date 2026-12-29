use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum TransitOperator {
    Kci,
    Mrtj,
    Tj,
    Jaklingko,
    Lrtj,
    Lrtjbdb,
}

impl TransitOperator {
    pub fn display_name(&self) -> &'static str {
        match self {
            Self::Kci => "KRL Commuter Line",
            Self::Mrtj => "MRT Jakarta",
            Self::Tj => "TransJakarta",
            Self::Jaklingko => "JakLingko",
            Self::Lrtj => "LRT Jakarta",
            Self::Lrtjbdb => "LRT Jabodebek",
        }
    }

    pub fn short_code(&self) -> &'static str {
        match self {
            Self::Kci => "KRL",
            Self::Mrtj => "MRT",
            Self::Tj => "TJ",
            Self::Jaklingko => "JAK",
            Self::Lrtj => "LRTJ",
            Self::Lrtjbdb => "LRT",
        }
    }

    pub fn accent_hex(&self) -> &'static str {
        match self {
            Self::Kci => "#F43F5E",
            Self::Mrtj => "#0EA5E9",
            Self::Tj => "#3B82F6",
            Self::Jaklingko => "#10B981",
            Self::Lrtj => "#F59E0B",
            Self::Lrtjbdb => "#A855F7",
        }
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct Coordinate {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Station {
    pub code: String,
    pub name: String,
    pub operator: TransitOperator,
    pub operator_short: String,
    pub accent_hex: String,
    pub lines: Vec<String>,
    pub coord: Coordinate,
    pub hub_slug: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransitLine {
    pub code: String,
    pub name: String,
    pub operator: TransitOperator,
    pub peak_headway_min: u32,
    pub offpeak_headway_min: u32,
    pub avg_speed_kmh: f64,
    pub flat_fare_idr: Option<u32>,
    pub station_codes: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RoutePreset {
    pub id: String,
    pub label: String,
    pub operator: TransitOperator,
    pub line_code: String,
    pub stop_code: String,
    pub stop_name: String,
    pub direction: String,
    pub peak_headway_min: u32,
    pub offpeak_headway_min: u32,
    pub base_fare_idr: u32,
    pub polyline: Vec<Coordinate>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArrivalItem {
    pub route_code: String,
    pub operator: TransitOperator,
    pub destination: String,
    pub eta_minutes: u32,
    pub scheduled_time: String,
    pub headway_minutes: u32,
    pub crowd_level: String,
    pub fare_idr: u32,
    pub is_live: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScheduleBoard {
    pub preset_id: String,
    pub mode_index: usize,
    pub total_modes: usize,
    pub active_label: String,
    pub operator: TransitOperator,
    pub operator_name: String,
    pub accent_hex: String,
    pub line_code: String,
    pub stop_code: String,
    pub stop_name: String,
    pub direction: String,
    pub arrivals: Vec<ArrivalItem>,
    pub full_day_times: Vec<String>,
    pub updated_at_wib: String,
    pub data_source: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VehiclePosition {
    pub vehicle_id: String,
    pub route_code: String,
    pub line_name: String,
    pub operator: TransitOperator,
    pub operator_short: String,
    pub accent_hex: String,
    pub current_coord: Coordinate,
    pub prev_stop_name: String,
    pub next_stop_name: String,
    pub eta_next_stop_min: u32,
    pub speed_kmh: u32,
    pub progress_ratio: f64,
    pub status_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RouteLeg {
    pub operator: TransitOperator,
    pub operator_name: String,
    pub operator_short: String,
    pub accent_hex: String,
    pub line_code: String,
    pub line_name: String,
    pub from_stop: String,
    pub to_stop: String,
    pub stops_count: usize,
    pub duration_min: u32,
    pub wait_min: u32,
    pub fare_idr: u32,
    pub distance_km: f64,
    pub polyline: Vec<Coordinate>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RoutePriority {
    Balanced,
    Fastest,
    Cheapest,
    Shortest,
}

impl Default for RoutePriority {
    fn default() -> Self {
        Self::Balanced
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ItineraryStep {
    pub kind: String, // "walk" | "ride" | "transfer" | "arrive"
    pub title: String,
    pub detail: String,
    pub line_code: Option<String>,
    pub accent_hex: String,
    pub depart_time: String,
    pub arrive_time: String,
    pub duration_min: u32,
    pub fare_idr: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RouteRecommendation {
    pub id: String,
    pub title: String,
    pub badge: String,
    pub summary: String,
    pub depart_time_wib: String,
    pub arrive_time_wib: String,
    pub total_duration_min: u32,
    pub total_fare_idr: u32,
    pub total_distance_km: f64,
    pub transfers: usize,
    pub overall_score: f64,
    pub time_score: f64,
    pub cost_score: f64,
    pub distance_score: f64,
    pub legs: Vec<RouteLeg>,
    pub steps: Vec<ItineraryStep>,
    pub monitored_vehicle: VehiclePosition,
    pub live_vehicles: Vec<VehiclePosition>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RouteQueryResult {
    pub from_query: String,
    pub to_query: String,
    pub resolved_from: String,
    pub resolved_to: String,
    pub priority: RoutePriority,
    pub recommendations: Vec<RouteRecommendation>,
    pub updated_at_wib: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CostEntry {
    pub id: String,
    pub timestamp_wib: String,
    pub date_ymd: String,
    pub from_name: String,
    pub to_name: String,
    pub operators: Vec<TransitOperator>,
    pub route_summary: String,
    pub fare_idr: u32,
    pub duration_min: u32,
    pub distance_km: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OperatorCostBreakdown {
    pub operator: TransitOperator,
    pub operator_name: String,
    pub accent_hex: String,
    pub total_idr: u32,
    pub trip_count: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CostSummary {
    pub today_idr: u32,
    pub this_week_idr: u32,
    pub this_month_idr: u32,
    pub total_trips: usize,
    pub by_operator: Vec<OperatorCostBreakdown>,
    pub recent_entries: Vec<CostEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FleetModeStat {
    pub operator_short: String,
    pub operator_name: String,
    pub accent_hex: String,
    pub active_count: usize,
    pub sample_status: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FleetWidgetPayload {
    pub total_live: usize,
    pub by_operator: Vec<FleetModeStat>,
    pub vehicles: Vec<VehiclePosition>,
    pub updated_at_wib: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CombinedWidgetPayload {
    pub schedule: ScheduleBoard,
    pub top_route: Option<RouteRecommendation>,
    pub alternatives: Vec<RouteRecommendation>,
    pub live_vehicles_count: usize,
    pub today_spend_idr: u32,
    pub updated_at_wib: String,
}
