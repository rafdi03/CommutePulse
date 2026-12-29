use std::collections::HashMap;
use std::sync::RwLock;
use std::time::{Duration, Instant};

use commute_core::models::{Coordinate, Station, TransitOperator};
use commute_core::COMMUTE_API_BASE_URL;
use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArmadaInfo {
    pub operator_code: String,
    pub operator_name: String,
    pub operator_short: String,
    pub line_code: String,
    pub line_name: String,
    pub accent_hex: String,
    pub source: String,
    pub station_count: usize,
}

struct CacheEntry {
    body: Value,
    fetched_at: Instant,
    ttl: Duration,
}

/// Ultra-lightweight, zero-extra-crate live client for ALL 15 endpoints of
/// Commute Data Platform API (`https://api.commute.shiorilabs.id`) with RAM TTL cache.
pub struct CommuteApiClient {
    cache: RwLock<HashMap<String, CacheEntry>>,
    synced_stations: RwLock<Vec<Station>>,
    synced_armada: RwLock<Vec<ArmadaInfo>>,
}

impl Default for CommuteApiClient {
    fn default() -> Self {
        Self::new()
    }
}

impl CommuteApiClient {
    pub fn new() -> Self {
        Self {
            cache: RwLock::new(HashMap::new()),
            synced_stations: RwLock::new(Vec::new()),
            synced_armada: RwLock::new(Vec::new()),
        }
    }

    pub async fn get_json(&self, path: &str, ttl_secs: u64) -> Result<Value, String> {
        if let Ok(guard) = self.cache.read() {
            if let Some(entry) = guard.get(path) {
                if entry.fetched_at.elapsed() < entry.ttl {
                    return Ok(entry.body.clone());
                }
            }
        }

        let url = format!("{}{}", COMMUTE_API_BASE_URL, path);
        let output = tokio::process::Command::new("curl")
            .args([
                "-sS",
                "-L",
                "--compressed",
                "--max-time",
                "6",
                "-H",
                "Accept: application/json",
                "-H",
                "User-Agent: CommutePulse/1.0",
                &url,
            ])
            .output()
            .await
            .map_err(|e| format!("curl exec error: {e}"))?;

        if !output.status.success() {
            return Err(format!(
                "upstream curl failed ({}): {}",
                output.status,
                String::from_utf8_lossy(&output.stderr)
            ));
        }

        let val: Value = serde_json::from_slice(&output.stdout)
            .map_err(|e| format!("invalid JSON from {path}: {e}"))?;

        if let Ok(mut guard) = self.cache.write() {
            guard.insert(
                path.to_string(),
                CacheEntry {
                    body: val.clone(),
                    fetched_at: Instant::now(),
                    ttl: Duration::from_secs(ttl_secs),
                },
            );
        }

        Ok(val)
    }

    /// Background sync of ALL operators/lines (`/operators`) and ALL stations (`/stations`)
    /// from `https://api.commute.shiorilabs.id`.
    pub async fn sync_all_from_api(&self) -> (usize, usize) {
        let (st_count, line_count) = tokio::join!(self.sync_all_stations(), self.sync_all_operators());
        (st_count, line_count)
    }

    pub async fn sync_all_operators(&self) -> usize {
        let Ok(val) = self.get_json("/operators", 3600).await else {
            return 0;
        };

        let ops = if let Some(arr) = val.as_array() {
            arr.as_slice()
        } else if let Some(arr) = val.get("data").and_then(|d| d.as_array()) {
            arr.as_slice()
        } else if let Some(arr) = val.get("operators").and_then(|d| d.as_array()) {
            arr.as_slice()
        } else {
            return 0;
        };

        let mut list = Vec::new();
        for op in ops {
            let op_code = op
                .get("code")
                .or_else(|| op.get("id"))
                .and_then(|v| v.as_str())
                .unwrap_or("KCI")
                .to_uppercase();
            let op_name = op
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or(&op_code)
                .to_string();
            let parsed_op = map_operator(&op_code);

            if let Some(lines) = op.get("lines").and_then(|v| v.as_array()) {
                for l in lines {
                    let line_code = l
                        .get("lineCode")
                        .or_else(|| l.get("code"))
                        .or_else(|| l.get("id"))
                        .and_then(|v| v.as_str())
                        .or_else(|| l.as_str())
                        .unwrap_or("")
                        .to_string();
                    if line_code.is_empty() {
                        continue;
                    }
                    let line_name = l
                        .get("name")
                        .and_then(|v| v.as_str())
                        .map(ToString::to_string)
                        .unwrap_or_else(|| format!("{} {}", op_name, line_code));
                    let color = l
                        .get("colorCode")
                        .or_else(|| l.get("color"))
                        .or_else(|| l.get("colour"))
                        .and_then(|v| v.as_str())
                        .filter(|c| c.starts_with('#'))
                        .unwrap_or_else(|| parsed_op.accent_hex())
                        .to_string();
                    let st_count = l
                        .get("station_count")
                        .or_else(|| l.get("stations_count"))
                        .and_then(|v| v.as_u64())
                        .unwrap_or(0) as usize;

                    list.push(ArmadaInfo {
                        operator_code: op_code.clone(),
                        operator_name: op_name.clone(),
                        operator_short: parsed_op.short_code().to_string(),
                        line_code,
                        line_name,
                        accent_hex: color,
                        source: "Commute Data API Live".into(),
                        station_count: st_count,
                    });
                }
            }
        }

        let count = list.len();
        if let Ok(mut guard) = self.synced_armada.write() {
            *guard = list;
        }
        count
    }

    pub async fn sync_all_stations(&self) -> usize {
        let Ok(val) = self.get_json("/stations", 3600).await else {
            return 0;
        };

        let items = if let Some(arr) = val.as_array() {
            arr.as_slice()
        } else if let Some(arr) = val.get("data").and_then(|d| d.as_array()) {
            arr.as_slice()
        } else if let Some(arr) = val.get("stations").and_then(|d| d.as_array()) {
            arr.as_slice()
        } else {
            return 0;
        };

        let mut parsed = Vec::with_capacity(items.len());
        for item in items {
            let Some(code) = item
                .get("code")
                .or_else(|| item.get("station_code"))
                .or_else(|| item.get("id"))
                .and_then(|v| v.as_str())
            else {
                continue;
            };
            let Some(name) = item.get("name").and_then(|v| v.as_str()) else {
                continue;
            };
            let op_str = item
                .get("operator")
                .or_else(|| item.get("operator_code"))
                .and_then(|v| v.as_str())
                .unwrap_or("KCI");
            let operator = map_operator(op_str);

            let lat = item
                .get("lat")
                .or_else(|| item.get("latitude"))
                .and_then(|v| v.as_f64())
                .unwrap_or(-6.22);
            let lon = item
                .get("lon")
                .or_else(|| item.get("lng"))
                .or_else(|| item.get("longitude"))
                .and_then(|v| v.as_f64())
                .unwrap_or(106.82);

            let lines: Vec<String> = item
                .get("lines")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|x| {
                            x.as_str()
                                .or_else(|| x.get("code").and_then(|c| c.as_str()))
                                .map(ToString::to_string)
                        })
                        .collect()
                })
                .unwrap_or_else(|| vec![op_str.to_string()]);

            let hub_slug = item
                .get("hub_slug")
                .or_else(|| item.get("hub"))
                .and_then(|v| v.as_str())
                .map(ToString::to_string);

            parsed.push(Station {
                code: code.to_string(),
                name: name.to_string(),
                operator,
                operator_short: operator.short_code().to_string(),
                accent_hex: operator.accent_hex().to_string(),
                lines,
                coord: Coordinate { lat, lon },
                hub_slug,
            });
        }

        let count = parsed.len();
        if let Ok(mut guard) = self.synced_stations.write() {
            *guard = parsed;
        }
        count
    }

    pub fn get_synced_stations(&self) -> Vec<Station> {
        self.synced_stations
            .read()
            .map(|g| g.clone())
            .unwrap_or_default()
    }

    pub fn get_synced_armada(&self) -> Vec<ArmadaInfo> {
        self.synced_armada
            .read()
            .map(|g| g.clone())
            .unwrap_or_default()
    }

    // ================= ALL 15 COMMUTE DATA API ENDPOINTS =================

    pub async fn operators(&self) -> Result<Value, String> {
        self.get_json("/operators", 3600).await
    }
    pub async fn stations(&self) -> Result<Value, String> {
        self.get_json("/stations", 3600).await
    }
    pub async fn stations_by_operator(&self, operator: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}"), 3600).await
    }
    pub async fn station_detail(&self, operator: &str, code: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}"), 1800).await
    }
    pub async fn station_timetable(&self, operator: &str, code: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}/timetable"), 300).await
    }
    pub async fn station_timetable_grouped(&self, operator: &str, code: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}/timetable/grouped"), 300).await
    }
    pub async fn station_timetable_line(&self, operator: &str, code: &str, line: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}/timetable/{line}"), 300).await
    }
    pub async fn station_transfers(&self, operator: &str, code: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}/transfers"), 1800).await
    }
    pub async fn station_exits(&self, operator: &str, code: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}/exits"), 3600).await
    }
    pub async fn station_headway(&self, operator: &str, code: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}/headway"), 600).await
    }
    pub async fn station_density(&self, operator: &str, code: &str) -> Result<Value, String> {
        self.get_json(&format!("/stations/{operator}/{code}/density"), 180).await
    }
    pub async fn line_detail(&self, operator: &str, line: &str) -> Result<Value, String> {
        self.get_json(&format!("/lines/{operator}/{line}"), 3600).await
    }
    pub async fn hubs(&self) -> Result<Value, String> {
        self.get_json("/hubs", 3600).await
    }
    pub async fn hub_detail(&self, slug: &str) -> Result<Value, String> {
        self.get_json(&format!("/hubs/{slug}"), 3600).await
    }
    pub async fn fares(&self, from: &str, to: &str) -> Result<Value, String> {
        self.get_json(&format!("/fares/{from}/{to}"), 1800).await
    }
}

pub fn map_operator(code: &str) -> TransitOperator {
    match code.to_uppercase().as_str() {
        "KCI" | "KRL" => TransitOperator::Kci,
        "MRTJ" | "MRT" => TransitOperator::Mrtj,
        "TJ" | "TRANSJAKARTA" => TransitOperator::Tj,
        "JAK" | "JAKLINGKO" => TransitOperator::Jaklingko,
        "LRTJ" => TransitOperator::Lrtj,
        "LRT" | "LRTJBDB" => TransitOperator::Lrtjbdb,
        _ => TransitOperator::Kci,
    }
}
