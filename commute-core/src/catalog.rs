use std::collections::{HashMap, HashSet};

use crate::models::{Coordinate, RoutePreset, Station, TransitLine, TransitOperator};
use crate::pack::transit_pack;

/// Haversine distance in kilometers between two GPS coordinates.
pub fn haversine_km(a: Coordinate, b: Coordinate) -> f64 {
    let r = 6371.0_f64;
    let d_lat = (b.lat - a.lat).to_radians();
    let d_lon = (b.lon - a.lon).to_radians();
    let lat1 = a.lat.to_radians();
    let lat2 = b.lat.to_radians();
    let h = (d_lat / 2.0).sin().powi(2) + lat1.cos() * lat2.cos() * (d_lon / 2.0).sin().powi(2);
    2.0 * r * h.sqrt().asin()
}

pub fn polyline_distance_km(points: &[Coordinate]) -> f64 {
    points.windows(2).map(|w| haversine_km(w[0], w[1])).sum()
}

/// Build all 7,680+ official stops/stations from the embedded GTFS + Rail pack,
/// enriched with the line codes serving each stop.
pub fn default_stations() -> Vec<Station> {
    let pack = transit_pack();
    let mut stop_lines: HashMap<&str, Vec<String>> = HashMap::with_capacity(pack.stops.len());

    for ln in &pack.lines {
        for sc in &ln.stops {
            let entry = stop_lines.entry(sc.as_str()).or_default();
            if !entry.iter().any(|c| c == &ln.code) {
                entry.push(ln.code.clone());
            }
        }
    }

    pack.stops
        .iter()
        .map(|s| Station {
            code: s.code.clone(),
            name: s.name.clone(),
            operator: s.operator,
            operator_short: s.operator.short_code().to_string(),
            accent_hex: s.operator.accent_hex().to_string(),
            lines: stop_lines.remove(s.code.as_str()).unwrap_or_default(),
            coord: s.coord,
            hub_slug: None,
        })
        .collect()
}

/// Build deduplicated representative `TransitLine` list across all 241+ routes & rail lines.
pub fn default_lines() -> Vec<TransitLine> {
    let pack = transit_pack();
    let mut seen: HashSet<(TransitOperator, String)> = HashSet::new();
    let mut out = Vec::new();

    for ln in &pack.lines {
        let op = ln.operator();
        let key = (op, ln.code.to_uppercase());
        if !seen.insert(key) {
            continue;
        }
        let speed = match op {
            TransitOperator::Kci => 42.0,
            TransitOperator::Mrtj => 40.0,
            TransitOperator::Lrtjbdb | TransitOperator::Lrtj => 44.0,
            TransitOperator::Tj => 22.0,
            TransitOperator::Jaklingko => 18.0,
        };
        out.push(TransitLine {
            code: ln.code.clone(),
            name: ln.name.clone(),
            operator: op,
            peak_headway_min: ln.hw.max(3),
            offpeak_headway_min: (ln.hw + 4).max(5),
            avg_speed_kmh: speed,
            flat_fare_idr: ln.fare,
            station_codes: ln.stops.clone(),
        });
    }
    out
}

/// Default Widget 1 slide presets using REAL GTFS + Rail stop codes and official shapes.
pub fn default_widget_presets() -> Vec<RoutePreset> {
    let pack = transit_pack();

    let make = |id: &str, label: &str, line_code: &str, stop_hint: &str, dir: &str| -> Option<RoutePreset> {
        let ln = pack
            .lines
            .iter()
            .find(|l| l.id == line_code || l.code.eq_ignore_ascii_case(line_code))?;
        let st_code = ln
            .stops
            .iter()
            .find(|c| {
                pack.stops
                    .iter()
                    .find(|s| s.code == **c)
                    .map(|s| s.name.to_lowercase().contains(&stop_hint.to_lowercase()))
                    .unwrap_or(false)
            })
            .or_else(|| ln.stops.first())?;
        let st = pack.stops.iter().find(|s| s.code == *st_code)?;
        let op = ln.operator();
        Some(RoutePreset {
            id: id.into(),
            label: label.into(),
            operator: op,
            line_code: ln.code.clone(),
            stop_code: st.code.clone(),
            stop_name: st.name.clone(),
            direction: dir.into(),
            peak_headway_min: ln.hw.max(3),
            offpeak_headway_min: (ln.hw + 4).max(5),
            base_fare_idr: ln.fare.unwrap_or(match op {
                TransitOperator::Mrtj => 4000,
                TransitOperator::Lrtjbdb => 5000,
                _ => 3000,
            }),
            polyline: ln.full_shape(),
        })
    };

    [
        make("tj-d21-tnt", "TJ D21 · St. Tj. Barat 2", "D21", "Tj. Barat 2", "St. MRT Lebak Bulus via Fatmawati"),
        make("jak-95-psm", "JAK.95 · Term. Pasar Minggu 2", "JAK.95", "Pasar Minggu", "Cipete Raya – Lebak Bulus"),
        make("mrt-ftm", "MRT · Fatmawati Indomaret", "MRT", "Fatmawati", "Bundaran HI via Cipete Raya"),
        make("krl-b-bjd", "KRL Lin Bogor · Bojonggede", "B", "Bojong", "Jakarta Kota via Pasar Minggu / Tj. Barat"),
        make("tj-1-dka", "TJ 1 · Dukuh Atas", "1", "Dukuh Atas", "Blok M – Kota"),
        make("lrt-cb", "LRT Cibubur · Dukuh Atas", "CB", "Dukuh Atas", "Harjamukti"),
    ]
    .into_iter()
    .flatten()
    .collect()
}

pub fn segment_waypoints(_from_code: &str, _to_code: &str) -> Vec<Coordinate> {
    Vec::new()
}

/// Official KRL fare based on distance in km.
pub fn krl_fare_idr(distance_km: f64) -> u32 {
    if distance_km <= 25.0 {
        3000
    } else {
        let extra_blocks = ((distance_km - 25.0) / 10.0).ceil() as u32;
        3000 + extra_blocks * 1000
    }
}

/// Official MRT Jakarta fare based on distance in km (Rp 3.000 - Rp 14.000).
pub fn mrt_fare_idr(distance_km: f64) -> u32 {
    let raw = 3000 + (distance_km.ceil() as u32) * 1000;
    raw.clamp(3000, 14000)
}

/// Official LRT Jabodebek fare (Rp 5.000 first km + Rp 700/km, capped Rp 20.000).
pub fn lrt_fare_idr(distance_km: f64) -> u32 {
    let extra = (distance_km.max(1.0) - 1.0) * 700.0;
    let rounded = (((5000.0 + extra) / 1000.0).ceil() as u32) * 1000;
    rounded.clamp(5000, 20000)
}
