use std::collections::HashMap;
use std::fmt;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use chrono::{Datelike, Duration};

use crate::estimator::now_wib;
use crate::models::{CostEntry, CostSummary, OperatorCostBreakdown, TransitOperator};

static ID_SEQ: AtomicU64 = AtomicU64::new(1);

#[derive(Debug)]
pub enum TrackerError {
    Io(std::io::Error),
    Serde(serde_json::Error),
}

impl fmt::Display for TrackerError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Io(e) => write!(f, "I/O error: {e}"),
            Self::Serde(e) => write!(f, "Serialization error: {e}"),
        }
    }
}

impl std::error::Error for TrackerError {}

impl From<std::io::Error> for TrackerError {
    fn from(e: std::io::Error) -> Self {
        Self::Io(e)
    }
}

impl From<serde_json::Error> for TrackerError {
    fn from(e: serde_json::Error) -> Self {
        Self::Serde(e)
    }
}

/// Ultra-lightweight persistent transport cost tracker (zero C deps, compact JSON).
pub struct CostTracker {
    storage_path: PathBuf,
}

impl CostTracker {
    pub fn new(storage_path: impl AsRef<Path>) -> Self {
        Self {
            storage_path: storage_path.as_ref().to_path_buf(),
        }
    }

    pub fn load_entries(&self) -> Result<Vec<CostEntry>, TrackerError> {
        if !self.storage_path.exists() {
            return Ok(Vec::new());
        }
        let raw = fs::read_to_string(&self.storage_path)?;
        if raw.trim().is_empty() {
            return Ok(Vec::new());
        }
        Ok(serde_json::from_str(&raw)?)
    }

    fn save_entries(&self, entries: &[CostEntry]) -> Result<(), TrackerError> {
        if let Some(parent) = self.storage_path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let tmp = self.storage_path.with_extension("tmp");
        // Compact JSON (smaller & faster to parse than pretty-printed JSON)
        let data = serde_json::to_string(entries)?;
        fs::write(&tmp, data)?;
        fs::rename(&tmp, &self.storage_path)?;
        Ok(())
    }

    pub fn record_trip(
        &self,
        from_name: String,
        to_name: String,
        operators: Vec<TransitOperator>,
        route_summary: String,
        fare_idr: u32,
        duration_min: u32,
        distance_km: f64,
    ) -> Result<CostEntry, TrackerError> {
        let mut entries = self.load_entries()?;
        let wib = now_wib();
        let seq = ID_SEQ.fetch_add(1, Ordering::Relaxed);
        let entry = CostEntry {
            id: format!("cp-{}-{}", wib.timestamp_millis(), seq),
            timestamp_wib: wib.format("%Y-%m-%d %H:%M WIB").to_string(),
            date_ymd: wib.format("%Y-%m-%d").to_string(),
            from_name,
            to_name,
            operators,
            route_summary,
            fare_idr,
            duration_min,
            distance_km,
        };
        entries.insert(0, entry.clone());
        self.save_entries(&entries)?;
        Ok(entry)
    }

    pub fn summary(&self) -> Result<CostSummary, TrackerError> {
        let entries = self.load_entries()?;
        Ok(summarize_entries(&entries))
    }
}

/// Pure in-memory summary helper (used by server RAM cache for nanosecond reads).
pub fn summarize_entries(entries: &[CostEntry]) -> CostSummary {
    let wib = now_wib();
    let today = wib.format("%Y-%m-%d").to_string();
    let month_prefix = format!("{:04}-{:02}", wib.year(), wib.month());
    let week_start = (wib - Duration::days(6)).format("%Y-%m-%d").to_string();

    let mut today_idr = 0u32;
    let mut this_week_idr = 0u32;
    let mut this_month_idr = 0u32;
    let mut op_map: HashMap<TransitOperator, (u32, u32)> = HashMap::with_capacity(6);

    for e in entries {
        if e.date_ymd == today {
            today_idr += e.fare_idr;
        }
        if e.date_ymd >= week_start {
            this_week_idr += e.fare_idr;
        }
        if e.date_ymd.starts_with(&month_prefix) {
            this_month_idr += e.fare_idr;
        }
        if let Some(&primary_op) = e.operators.first() {
            let slot = op_map.entry(primary_op).or_insert((0, 0));
            slot.0 += e.fare_idr;
            slot.1 += 1;
        }
    }

    let mut by_operator: Vec<OperatorCostBreakdown> = op_map
        .into_iter()
        .map(|(operator, (total_idr, trip_count))| OperatorCostBreakdown {
            operator,
            operator_name: operator.display_name().to_string(),
            accent_hex: operator.accent_hex().to_string(),
            total_idr,
            trip_count,
        })
        .collect();
    by_operator.sort_by(|a, b| b.total_idr.cmp(&a.total_idr));

    CostSummary {
        today_idr,
        this_week_idr,
        this_month_idr,
        total_trips: entries.len(),
        by_operator,
        recent_entries: entries.iter().take(15).cloned().collect(),
    }
}
