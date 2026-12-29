use std::collections::{HashMap, HashSet};

use chrono::{DateTime, Duration, FixedOffset, Timelike, Utc};

use crate::catalog::{default_lines, default_stations};
use crate::models::{
    ArrivalItem, Coordinate, RoutePreset, ScheduleBoard, Station, TransitLine, TransitOperator,
    VehiclePosition,
};
use crate::pack::transit_pack;

pub fn now_wib() -> DateTime<FixedOffset> {
    let wib = FixedOffset::east_opt(7 * 3600).expect("valid WIB offset");
    Utc::now().with_timezone(&wib)
}

pub fn is_peak_hour(wib: DateTime<FixedOffset>) -> bool {
    let h = wib.hour();
    (6..=9).contains(&h) || (16..=20).contains(&h)
}

fn build_full_day_times(peak_hw: u32, offpeak_hw: u32) -> Vec<String> {
    let mut times = Vec::with_capacity(96);
    let mut mins = 5 * 60; // 05:00 WIB
    let end_mins = 23 * 60; // 23:00 WIB
    while mins <= end_mins {
        let h = mins / 60;
        let m = mins % 60;
        times.push(format!("{h:02}:{m:02}"));
        let peak = (6..=9).contains(&h) || (16..=20).contains(&h);
        mins += if peak { peak_hw } else { offpeak_hw }.max(3);
    }
    times
}

/// Generate the next `count` estimated arrivals + full-day timetable for a preset.
pub fn build_schedule_board(
    presets: &[RoutePreset],
    mode_index: usize,
    wib: DateTime<FixedOffset>,
    count: usize,
    data_source: &str,
) -> ScheduleBoard {
    let safe_idx = if presets.is_empty() {
        0
    } else {
        mode_index % presets.len()
    };
    let preset = &presets[safe_idx];
    build_board_for_params(
        &preset.id,
        safe_idx,
        presets.len(),
        &preset.label,
        preset.operator,
        &preset.line_code,
        &preset.stop_code,
        &preset.stop_name,
        &preset.direction,
        preset.peak_headway_min,
        preset.offpeak_headway_min,
        preset.base_fare_idr,
        wib,
        count,
        data_source,
    )
}

/// Generate schedule board for ANY station and line in the Jabodetabek network.
pub fn build_station_schedule(
    station: &Station,
    lines: &[TransitLine],
    wib: DateTime<FixedOffset>,
    count: usize,
) -> ScheduleBoard {
    let line = station
        .lines
        .first()
        .and_then(|lc| lines.iter().find(|l| l.code == *lc))
        .unwrap_or(&lines[0]);

    let direction = format!("{} (PP)", line.name);
    let base_fare = line.flat_fare_idr.unwrap_or(match line.operator {
        TransitOperator::Mrtj => 4000,
        TransitOperator::Lrtjbdb => 5000,
        _ => 3000,
    });

    build_board_for_params(
        &format!("st-{}", station.code),
        0,
        1,
        &format!("{} · {}", line.code, station.name),
        station.operator,
        &line.code,
        &station.code,
        &station.name,
        &direction,
        line.peak_headway_min,
        line.offpeak_headway_min,
        base_fare,
        wib,
        count,
        "CommutePulse Realtime Graph",
    )
}

/// Build a dedicated schedule board specifically for a chosen `(line, stop)` pair.
pub fn build_line_schedule_for_stop(
    line: &TransitLine,
    stop_name: &str,
    stop_code: &str,
    wib: DateTime<FixedOffset>,
    count: usize,
) -> ScheduleBoard {
    let base_fare = line.flat_fare_idr.unwrap_or(match line.operator {
        TransitOperator::Mrtj => 4000,
        TransitOperator::Lrtjbdb => 5000,
        _ => 3000,
    });
    build_board_for_params(
        &format!("line-{}-{}", line.code, stop_code),
        0,
        1,
        &format!("{} · {}", line.code, stop_name),
        line.operator,
        &line.code,
        stop_code,
        stop_name,
        &format!("{} (PP)", line.name),
        line.peak_headway_min,
        line.offpeak_headway_min,
        base_fare,
        wib,
        count,
        "CommutePulse Realtime Graph",
    )
}

/// Generate `units` live vehicles distributed along a leg/route polyline at the given WIB time.
pub fn build_leg_vehicles(
    line_code: &str,
    line_name: &str,
    operator: TransitOperator,
    from_stop: &str,
    to_stop: &str,
    headway_min: u32,
    polyline: &[Coordinate],
    wib: DateTime<FixedOffset>,
    units: usize,
) -> Vec<VehiclePosition> {
    if polyline.len() < 2 || units == 0 {
        return Vec::new();
    }
    let cycle_secs = (headway_min.max(3) as f64) * 60.0;
    let secs_of_day = (wib.hour() * 3600 + wib.minute() * 60 + wib.second()) as f64;
    let phase = (line_code.bytes().map(|b| b as u32).sum::<u32>() % 180) as f64;
    let speed_kmh = match operator {
        TransitOperator::Kci => 42,
        TransitOperator::Mrtj => 40,
        TransitOperator::Lrtjbdb | TransitOperator::Lrtj => 48,
        TransitOperator::Tj => 24,
        TransitOperator::Jaklingko => 18,
    };
    let label = if line_code.to_uppercase().starts_with(operator.short_code()) {
        line_code.to_string()
    } else {
        format!("{} {}", operator.short_code(), line_code)
    };

    let mut out = Vec::with_capacity(units);
    for idx in 0..units {
        let reverse = idx % 2 == 1;
        let offset = (idx as f64) * (cycle_secs / units as f64) + phase;
        let raw_t = ((secs_of_day + offset) % cycle_secs) / cycle_secs;
        let t = if reverse { 1.0 - raw_t } else { raw_t };
        let coord = interpolate_polyline(polyline, t);
        let eta_min = (((1.0 - raw_t) * headway_min as f64).ceil() as u32).max(1);
        let next_name = if reverse { from_stop } else { to_stop };
        let prev_name = if reverse { to_stop } else { from_stop };
        out.push(VehiclePosition {
            vehicle_id: format!("{}-{}-{:02}", operator.short_code(), line_code.to_uppercase(), idx + 1),
            route_code: line_code.to_string(),
            line_name: line_name.to_string(),
            operator,
            operator_short: operator.short_code().to_string(),
            accent_hex: operator.accent_hex().to_string(),
            current_coord: coord,
            prev_stop_name: prev_name.to_string(),
            next_stop_name: next_name.to_string(),
            eta_next_stop_min: eta_min,
            speed_kmh,
            progress_ratio: (t * 100.0).round() / 100.0,
            status_text: format!("{label} menuju {next_name} ({eta_min} mnt)"),
        });
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn build_board_for_params(
    preset_id: &str,
    mode_index: usize,
    total_modes: usize,
    active_label: &str,
    operator: TransitOperator,
    line_code: &str,
    stop_code: &str,
    stop_name: &str,
    direction: &str,
    peak_hw: u32,
    offpeak_hw: u32,
    base_fare: u32,
    wib: DateTime<FixedOffset>,
    count: usize,
    data_source: &str,
) -> ScheduleBoard {
    let peak = is_peak_hour(wib);
    let headway = if peak { peak_hw } else { offpeak_hw }.max(1);

    let phase_seed: u32 = line_code
        .bytes()
        .chain(stop_code.bytes())
        .fold(0u32, |acc, b| acc.wrapping_add(b as u32))
        % headway;

    let minutes_of_day = wib.hour() * 60 + wib.minute();
    let elapsed_in_cycle = (minutes_of_day + phase_seed) % headway;
    let first_eta = if elapsed_in_cycle == 0 {
        1
    } else {
        headway - elapsed_in_cycle
    };

    let crowd_level = if peak {
        match operator {
            TransitOperator::Kci => "Padat",
            TransitOperator::Tj | TransitOperator::Jaklingko => "Ramai",
            _ => "Sedang",
        }
    } else {
        "Lancar"
    };

    let mut arrivals = Vec::with_capacity(count);
    for i in 0..count {
        let eta = first_eta + (i as u32) * headway;
        let arrival_dt = wib + Duration::minutes(eta as i64);
        arrivals.push(ArrivalItem {
            route_code: line_code.to_string(),
            operator,
            destination: direction.to_string(),
            eta_minutes: eta,
            scheduled_time: arrival_dt.format("%H:%M").to_string(),
            headway_minutes: headway,
            crowd_level: crowd_level.to_string(),
            fare_idr: base_fare,
            is_live: true,
        });
    }

    ScheduleBoard {
        preset_id: preset_id.to_string(),
        mode_index,
        total_modes,
        active_label: active_label.to_string(),
        operator,
        operator_name: operator.display_name().to_string(),
        accent_hex: operator.accent_hex().to_string(),
        line_code: line_code.to_string(),
        stop_code: stop_code.to_string(),
        stop_name: stop_name.to_string(),
        direction: direction.to_string(),
        arrivals,
        full_day_times: build_full_day_times(peak_hw, offpeak_hw),
        updated_at_wib: wib.format("%H:%M WIB").to_string(),
        data_source: data_source.to_string(),
    }
}

/// Generate live-tracked vehicles moving strictly along real official GTFS + Rail shapes.
pub fn build_live_fleet(
    _stations: &[Station],
    _lines: &[TransitLine],
    wib: DateTime<FixedOffset>,
    operator_filter: Option<TransitOperator>,
) -> Vec<VehiclePosition> {
    let pack = transit_pack();
    let stop_names: HashMap<&str, &str> = pack
        .stops
        .iter()
        .map(|s| (s.code.as_str(), s.name.as_str()))
        .collect();
    let secs_of_day = (wib.hour() * 3600 + wib.minute() * 60 + wib.second()) as f64;
    let peak = is_peak_hour(wib);

    let mut seen_code: HashSet<(TransitOperator, String)> = HashSet::new();
    let mut fleet = Vec::with_capacity(280);

    for ln in &pack.lines {
        let op = ln.operator();
        if let Some(filter) = operator_filter {
            if op != filter {
                continue;
            }
        }
        if !seen_code.insert((op, ln.code.to_uppercase())) {
            continue;
        }
        if ln.shape.len() < 2 || ln.stops.len() < 2 {
            continue;
        }

        let poly = ln.full_shape();
        let is_rail = matches!(
            op,
            TransitOperator::Kci | TransitOperator::Mrtj | TransitOperator::Lrtjbdb | TransitOperator::Lrtj
        );
        let units = if is_rail { 2 } else { 1 };
        let headway = if peak { ln.hw } else { ln.hw + 3 }.max(4);
        let cycle_secs = ((ln.stops.len() as f64) * 95.0).max(360.0);
        let base_seed = ln.code.bytes().map(|b| b as u32).sum::<u32>() as f64 * 19.0;
        let speed_kmh = match op {
            TransitOperator::Kci => 42,
            TransitOperator::Mrtj => 40,
            TransitOperator::Lrtjbdb | TransitOperator::Lrtj => 44,
            TransitOperator::Tj => 22,
            TransitOperator::Jaklingko => 18,
        };
        let display_label = if ln.code.to_uppercase().starts_with(op.short_code()) {
            ln.code.clone()
        } else {
            format!("{} {}", op.short_code(), ln.code)
        };

        for idx in 0..units {
            let reverse = idx % 2 == 1;
            let offset = (idx as f64) * (cycle_secs / units as f64) + base_seed;
            let raw_t = ((secs_of_day + offset) % cycle_secs) / cycle_secs;
            let t = if reverse { 1.0 - raw_t } else { raw_t };

            let current_coord = interpolate_polyline(&poly, t);
            let stop_pos = (t * ((ln.stops.len() - 1) as f64)).round() as usize;
            let next_pos = if !reverse {
                (stop_pos + 1).min(ln.stops.len() - 1)
            } else {
                stop_pos.saturating_sub(1)
            };
            let prev_name = stop_names.get(ln.stops[stop_pos].as_str()).copied().unwrap_or("");
            let next_name = stop_names.get(ln.stops[next_pos].as_str()).copied().unwrap_or("");
            let eta_next = (((1.0 - raw_t) * headway as f64 * 0.5).ceil() as u32).max(1);

            fleet.push(VehiclePosition {
                vehicle_id: format!("{}-{}-{:02}", op.short_code(), ln.code.to_uppercase(), idx + 1),
                route_code: ln.code.clone(),
                line_name: ln.name.clone(),
                operator: op,
                operator_short: op.short_code().to_string(),
                accent_hex: op.accent_hex().to_string(),
                current_coord,
                prev_stop_name: prev_name.to_string(),
                next_stop_name: next_name.to_string(),
                eta_next_stop_min: eta_next,
                speed_kmh,
                progress_ratio: (t * 100.0).round() / 100.0,
                status_text: format!("{display_label} menuju {next_name} ({eta_next} mnt)"),
            });
        }
    }

    fleet
}

/// Interpolate a single monitored vehicle along a route polyline.
pub fn estimate_vehicle_position(
    route_code: &str,
    line_name: &str,
    operator: TransitOperator,
    prev_stop_name: &str,
    next_stop_name: &str,
    headway_min: u32,
    polyline: &[Coordinate],
    wib: DateTime<FixedOffset>,
) -> VehiclePosition {
    let cycle_secs = (headway_min.max(1) as f64) * 60.0;
    let secs_of_day = (wib.hour() * 3600 + wib.minute() * 60 + wib.second()) as f64;
    let phase = (route_code.bytes().map(|b| b as u32).sum::<u32>() % 180) as f64;
    let progress = ((secs_of_day + phase) % cycle_secs) / cycle_secs;

    let current_coord = interpolate_polyline(polyline, progress);
    let eta_min = (((1.0 - progress) * headway_min as f64).ceil() as u32).max(1);

    let speed_kmh = match operator {
        TransitOperator::Kci => 42,
        TransitOperator::Mrtj => 40,
        TransitOperator::Lrtjbdb | TransitOperator::Lrtj => 48,
        TransitOperator::Tj => 24,
        TransitOperator::Jaklingko => 18,
    };

    let status_text = if eta_min <= 2 {
        format!("{} {} segera tiba di {}", operator.short_code(), route_code, next_stop_name)
    } else {
        format!("{} {} menuju {} ({} mnt)", operator.short_code(), route_code, next_stop_name, eta_min)
    };

    VehiclePosition {
        vehicle_id: format!("{}-{}-LIVE", operator.short_code(), route_code),
        route_code: route_code.to_string(),
        line_name: line_name.to_string(),
        operator,
        operator_short: operator.short_code().to_string(),
        accent_hex: operator.accent_hex().to_string(),
        current_coord,
        prev_stop_name: prev_stop_name.to_string(),
        next_stop_name: next_stop_name.to_string(),
        eta_next_stop_min: eta_min,
        speed_kmh,
        progress_ratio: (progress * 100.0).round() / 100.0,
        status_text,
    }
}

pub fn interpolate_polyline(points: &[Coordinate], t: f64) -> Coordinate {
    if points.is_empty() {
        return Coordinate { lat: -6.2925, lon: 106.7926 };
    }
    if points.len() == 1 {
        return points[0];
    }
    let clamped = t.clamp(0.0, 1.0);
    let scaled = clamped * ((points.len() - 1) as f64);
    let idx = (scaled.floor() as usize).min(points.len() - 2);
    let frac = scaled - (idx as f64);
    let a = points[idx];
    let b = points[idx + 1];
    Coordinate {
        lat: a.lat + (b.lat - a.lat) * frac,
        lon: a.lon + (b.lon - a.lon) * frac,
    }
}

/// Helper to return live fleet using default tables.
pub fn live_fleet_default(wib: DateTime<FixedOffset>, op: Option<TransitOperator>) -> Vec<VehiclePosition> {
    build_live_fleet(&default_stations(), &default_lines(), wib, op)
}
