use std::cell::RefCell;
use std::cmp::Ordering;
use std::collections::{BinaryHeap, HashMap, HashSet};
use std::sync::OnceLock;

use chrono::{DateTime, Duration, FixedOffset};

use crate::catalog::{haversine_km, krl_fare_idr, lrt_fare_idr, mrt_fare_idr, polyline_distance_km};
use crate::estimator::{build_leg_vehicles, estimate_vehicle_position, is_peak_hour};
use crate::models::{
    Coordinate, ItineraryStep, RouteLeg, RoutePriority, RouteQueryResult, RouteRecommendation,
    TransitOperator,
};
use crate::pack::{transit_pack, TransitPack};

const NO_LINE: u16 = u16::MAX;
const NO_OP: u8 = u8::MAX;

#[inline(always)]
fn op_to_u8(op: Option<TransitOperator>) -> u8 {
    match op {
        Some(TransitOperator::Kci) => 0,
        Some(TransitOperator::Mrtj) => 1,
        Some(TransitOperator::Tj) => 2,
        Some(TransitOperator::Jaklingko) => 3,
        Some(TransitOperator::Lrtjbdb) => 4,
        Some(TransitOperator::Lrtj) => 5,
        None => NO_OP,
    }
}

#[inline(always)]
fn u8_to_op(code: u8) -> Option<TransitOperator> {
    match code {
        0 => Some(TransitOperator::Kci),
        1 => Some(TransitOperator::Mrtj),
        2 => Some(TransitOperator::Tj),
        3 => Some(TransitOperator::Jaklingko),
        4 => Some(TransitOperator::Lrtjbdb),
        5 => Some(TransitOperator::Lrtj),
        _ => None,
    }
}

#[derive(Clone, Copy)]
struct Edge {
    to: u32,
    line_idx: u16, // NO_LINE = walking/hub transfer
    from_pos: u16, // stop index on PackLine
    to_pos: u16,   // stop index on PackLine
    operator: u8,
    distance_km: f32,
    base_time_min: f32,
}

impl Edge {
    #[inline(always)]
    fn line(&self) -> Option<usize> {
        if self.line_idx == NO_LINE {
            None
        } else {
            Some(self.line_idx as usize)
        }
    }

    #[inline(always)]
    fn op(&self) -> Option<TransitOperator> {
        u8_to_op(self.operator)
    }
}

pub struct TransitGraph {
    pack: &'static TransitPack,
    adj: Vec<Vec<Edge>>,
    norm_stops: Vec<(String, String)>, // pre-normalized (name, lower_code) for zero-alloc search
    grid: HashMap<(i32, i32), Vec<usize>>,
    min_time_per_km: f64,
    min_dist_per_km: f64,
}

#[inline(always)]
fn grid_cell(c: Coordinate) -> (i32, i32) {
    ((c.lat * 250.0).floor() as i32, (c.lon * 250.0).floor() as i32)
}

#[inline(always)]
fn fast_chord_lb_km(a: Coordinate, b: Coordinate) -> f64 {
    let dlat = (a.lat - b.lat) * 109.5;
    let dlon = (a.lon - b.lon) * 108.5;
    dlat.hypot(dlon)
}

static GRAPH: OnceLock<TransitGraph> = OnceLock::new();

pub fn transit_graph() -> &'static TransitGraph {
    GRAPH.get_or_init(TransitGraph::build)
}

impl TransitGraph {
    fn build() -> Self {
        let pack = transit_pack();
        let n = pack.stops.len();
        let mut adj: Vec<Vec<Edge>> = vec![Vec::new(); n];

        let code_to_idx: HashMap<&str, usize> = pack
            .stops
            .iter()
            .enumerate()
            .map(|(i, s)| (s.code.as_str(), i))
            .collect();

        // 1. Add ride edges along all 423 GTFS + Rail lines
        for (line_idx, ln) in pack.lines.iter().enumerate() {
            let op = ln.operator();
            let is_rail = matches!(
                op,
                TransitOperator::Kci
                    | TransitOperator::Mrtj
                    | TransitOperator::Lrtj
                    | TransitOperator::Lrtjbdb
            );
            let default_speed = match op {
                TransitOperator::Kci => 42.0,
                TransitOperator::Mrtj => 40.0,
                TransitOperator::Lrtjbdb | TransitOperator::Lrtj => 44.0,
                TransitOperator::Tj => 22.0,
                TransitOperator::Jaklingko => 18.0,
            };

            for k in 0..ln.stops.len().saturating_sub(1) {
                let (Some(&u), Some(&v)) = (
                    code_to_idx.get(ln.stops[k].as_str()),
                    code_to_idx.get(ln.stops[k + 1].as_str()),
                ) else {
                    continue;
                };
                if u == v {
                    continue;
                }
                let shape_slice = ln.slice_shape(k, k + 1);
                let dist = if shape_slice.len() >= 2 {
                    polyline_distance_km(&shape_slice).max(0.15)
                } else {
                    (haversine_km(pack.stops[u].coord, pack.stops[v].coord) * 1.15).max(0.15)
                };

                let gtfs_dt = match (ln.mins.get(k), ln.mins.get(k + 1)) {
                    (Some(&t0), Some(&t1)) if t1 > t0 => t1 - t0,
                    _ => (dist / default_speed) * 60.0 + 0.8,
                }
                .clamp(0.8, 30.0);

                let line_u16 = u16::try_from(line_idx).expect("line_idx fits u16");
                let op_u8 = op_to_u8(Some(op));
                adj[u].push(Edge {
                    to: v as u32,
                    line_idx: line_u16,
                    from_pos: k as u16,
                    to_pos: (k + 1) as u16,
                    operator: op_u8,
                    distance_km: dist as f32,
                    base_time_min: gtfs_dt as f32,
                });

                // Rail lines run both ways on the same track; GTFS bus/Mikrotrans already have separate directional trips
                if is_rail {
                    adj[v].push(Edge {
                        to: u as u32,
                        line_idx: line_u16,
                        from_pos: (k + 1) as u16,
                        to_pos: k as u16,
                        operator: op_u8,
                        distance_km: dist as f32,
                        base_time_min: gtfs_dt as f32,
                    });
                }
            }
        }

        // 2. O(N) spatial grid hashing to connect intermodal transfers within 380m
        let mut grid: HashMap<(i32, i32), Vec<usize>> = HashMap::with_capacity(n);
        for (i, s) in pack.stops.iter().enumerate() {
            grid.entry(grid_cell(s.coord)).or_default().push(i);
        }

        for (i, s) in pack.stops.iter().enumerate() {
            let (gx, gy) = grid_cell(s.coord);
            for dx in -1..=1 {
                for dy in -1..=1 {
                    if let Some(bucket) = grid.get(&(gx + dx, gy + dy)) {
                        for &j in bucket {
                            if j <= i {
                                continue;
                            }
                            let dist = haversine_km(s.coord, pack.stops[j].coord);
                            if dist <= 0.38 {
                                let walk_min = (dist * 13.0 + 2.5).clamp(2.5, 7.5);
                                adj[i].push(Edge {
                                    to: j as u32,
                                    line_idx: NO_LINE,
                                    from_pos: 0,
                                    to_pos: 0,
                                    operator: NO_OP,
                                    distance_km: dist as f32,
                                    base_time_min: walk_min as f32,
                                });
                                adj[j].push(Edge {
                                    to: i as u32,
                                    line_idx: NO_LINE,
                                    from_pos: 0,
                                    to_pos: 0,
                                    operator: NO_OP,
                                    distance_km: dist as f32,
                                    base_time_min: walk_min as f32,
                                });
                            }
                        }
                    }
                }
            }
        }

        let mut min_time_per_km = f64::INFINITY;
        let mut min_dist_per_km = f64::INFINITY;
        for (u, edges) in adj.iter().enumerate() {
            let cu = pack.stops[u].coord;
            for e in edges {
                let cv = pack.stops[e.to as usize].coord;
                let chord = fast_chord_lb_km(cu, cv);
                if chord > 0.001 {
                    min_time_per_km = min_time_per_km.min((e.base_time_min as f64) / chord);
                    min_dist_per_km = min_dist_per_km.min((e.distance_km as f64) / chord);
                }
            }
        }
        let min_time_per_km = if min_time_per_km.is_finite() { min_time_per_km * 0.99 } else { 0.0 };
        let min_dist_per_km = if min_dist_per_km.is_finite() { min_dist_per_km * 0.99 } else { 0.0 };

        let norm_stops = pack
            .stops
            .iter()
            .map(|s| (normalize(&s.name), s.code.to_lowercase()))
            .collect();

        Self {
            pack,
            adj,
            norm_stops,
            grid,
            min_time_per_km,
            min_dist_per_km,
        }
    }

    /// Resolve a query string using pre-normalized stop names (zero per-stop string allocation).
    pub fn resolve_query(&self, query: &str) -> Vec<usize> {
        let q = normalize(query);
        if q.is_empty() {
            return Vec::new();
        }

        let mut scored: Vec<(usize, u32)> = Vec::with_capacity(32);
        let tokens: Vec<&str> = q.split_whitespace().collect();

        for (i, (sn, sc)) in self.norm_stops.iter().enumerate() {
            let s = &self.pack.stops[i];
            let is_rail = matches!(
                s.operator,
                TransitOperator::Kci | TransitOperator::Mrtj | TransitOperator::Lrtjbdb | TransitOperator::Lrtj
            );
            let rail_bonus = if is_rail { 40 } else { 0 };

            let score = if sc == &q || sn == &q {
                1000 + rail_bonus
            } else if sn.starts_with(&q) {
                700 + rail_bonus
            } else if sn.contains(&q) {
                500 + rail_bonus
            } else if q.contains(sn.as_str()) && sn.len() >= 4 {
                350 + rail_bonus
            } else {
                let hits = tokens.iter().filter(|t| t.len() >= 2 && sn.contains(**t)).count();
                if hits == tokens.len() && !tokens.is_empty() {
                    300 + rail_bonus
                } else if hits > 0 {
                    (hits as u32) * 80 + rail_bonus
                } else {
                    0
                }
            };

            if score > 0 {
                scored.push((i, score));
            }
        }

        if scored.is_empty() {
            return Vec::new();
        }
        scored.sort_by(|a, b| b.1.cmp(&a.1));

        let best_anchor = self.pack.stops[scored[0].0].coord;
        let top_score = scored[0].1;

        // Gather top matches near the anchor + all stops within 420m of anchor
        let mut out: Vec<usize> = scored
            .iter()
            .filter(|(idx, sc)| {
                *sc + 120 >= top_score || haversine_km(best_anchor, self.pack.stops[*idx].coord) <= 0.42
            })
            .take(12)
            .map(|x| x.0)
            .collect();

        let (gx, gy) = grid_cell(best_anchor);
        'grid_scan: for dx in -1..=1 {
            for dy in -1..=1 {
                if let Some(bucket) = self.grid.get(&(gx + dx, gy + dy)) {
                    for &i in bucket {
                        if haversine_km(best_anchor, self.pack.stops[i].coord) <= 0.35
                            && !out.contains(&i)
                        {
                            out.push(i);
                            if out.len() >= 20 {
                                break 'grid_scan;
                            }
                        }
                    }
                }
            }
        }
        out
    }
}

#[derive(Clone, Copy)]
struct SearchProfile {
    time_w: f64,
    cost_w: f64,
    dist_w: f64,
    road_penalty: f64,
    disallow_op: Option<TransitOperator>,
}

#[derive(Clone, Copy)]
struct HeapItem {
    est_cost: f64,
    cost: f64,
    node: usize,
    line_idx: Option<usize>,
}

impl PartialEq for HeapItem {
    fn eq(&self, other: &Self) -> bool {
        self.est_cost.to_bits() == other.est_cost.to_bits()
    }
}
impl Eq for HeapItem {}
impl PartialOrd for HeapItem {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for HeapItem {
    fn cmp(&self, other: &Self) -> Ordering {
        other.est_cost.partial_cmp(&self.est_cost).unwrap_or(Ordering::Equal)
    }
}

struct ScratchBuffers {
    is_goal: Vec<bool>,
    dist: Vec<f64>,
    prev: Vec<Option<PrevHop>>,
    touched: Vec<usize>,
    heap: BinaryHeap<HeapItem>,
}

impl ScratchBuffers {
    fn new(n: usize) -> Self {
        Self {
            is_goal: vec![false; n],
            dist: vec![f64::INFINITY; n],
            prev: vec![None; n],
            touched: Vec::with_capacity(1024),
            heap: BinaryHeap::with_capacity(512),
        }
    }
}

thread_local! {
    static DIJKSTRA_SCRATCH: RefCell<Option<ScratchBuffers>> = const { RefCell::new(None) };
}

/// Recommend & score multi-modal transit routes between ANY two places across ALL 7,680 stops & 423 lines.
pub fn recommend_routes(
    from: &str,
    to: &str,
    priority: RoutePriority,
    wib: DateTime<FixedOffset>,
) -> RouteQueryResult {
    let graph = transit_graph();
    let peak = is_peak_hour(wib);

    let mut starts = graph.resolve_query(from);
    let mut goals = graph.resolve_query(to);

    if starts.is_empty() {
        starts = graph.resolve_query("Tanjung Barat");
    }
    if goals.is_empty() {
        goals = graph.resolve_query("Fatmawati");
    }

    let resolved_from = starts
        .first()
        .map(|&i| graph.pack.stops[i].name.clone())
        .unwrap_or_else(|| from.to_string());
    let resolved_to = goals
        .first()
        .map(|&i| graph.pack.stops[i].name.clone())
        .unwrap_or_else(|| to.to_string());

    let profiles = [
        SearchProfile { time_w: 1.0, cost_w: 0.25, dist_w: 0.2, road_penalty: 1.0, disallow_op: None },
        SearchProfile { time_w: 0.35, cost_w: 2.2, dist_w: 0.1, road_penalty: 1.0, disallow_op: None },
        SearchProfile { time_w: 1.0, cost_w: 0.1, dist_w: 0.1, road_penalty: 2.6, disallow_op: None },
        SearchProfile { time_w: 0.85, cost_w: 0.3, dist_w: 0.2, road_penalty: 1.0, disallow_op: Some(TransitOperator::Jaklingko) },
        SearchProfile { time_w: 0.7, cost_w: 0.5, dist_w: 0.2, road_penalty: 1.0, disallow_op: Some(TransitOperator::Tj) },
    ];

    let n = graph.pack.stops.len();
    let mut seen_signatures: HashSet<String> = HashSet::new();
    let mut recommendations: Vec<RouteRecommendation> = Vec::new();

    let goal_center = goals
        .first()
        .map(|&g| graph.pack.stops[g].coord)
        .unwrap_or(Coordinate { lat: -6.2, lon: 106.8 });
    let r_goal_max = goals
        .iter()
        .map(|&g| fast_chord_lb_km(goal_center, graph.pack.stops[g].coord))
        .fold(0.0_f64, f64::max);

    DIJKSTRA_SCRATCH.with(|cell| {
        let mut guard = cell.borrow_mut();
        let scratch = guard.get_or_insert_with(|| ScratchBuffers::new(n));
        if scratch.is_goal.len() != n {
            *scratch = ScratchBuffers::new(n);
        }

        for &g in &goals {
            if g < n {
                scratch.is_goal[g] = true;
            }
        }

        for profile in profiles {
            if let Some(path) = run_dijkstra(
                graph,
                &starts,
                &scratch.is_goal,
                goal_center,
                r_goal_max,
                peak,
                profile,
                &mut scratch.dist,
                &mut scratch.prev,
                &mut scratch.touched,
                &mut scratch.heap,
            ) {
                if let Some(rec) = build_recommendation_from_path(graph, &path, peak, wib) {
                    let sig: String = rec
                        .legs
                        .iter()
                        .map(|l| l.line_code.as_str())
                        .collect::<Vec<_>>()
                        .join("->");
                    if !sig.is_empty() && seen_signatures.insert(sig) {
                        recommendations.push(rec);
                    }
                }
            }
        }

        for &g in &goals {
            if g < n {
                scratch.is_goal[g] = false;
            }
        }
    });

    score_and_rank(&mut recommendations, priority);
    recommendations.truncate(4);

    // Populate live vehicles only for the final top recommendations
    for rec in &mut recommendations {
        let mut live_vehicles = Vec::new();
        for leg in &rec.legs {
            live_vehicles.extend(build_leg_vehicles(
                &leg.line_code,
                &leg.line_name,
                leg.operator,
                &leg.from_stop,
                &leg.to_stop,
                (leg.wait_min * 2).max(5),
                &leg.polyline,
                wib,
                3,
            ));
        }
        rec.live_vehicles = live_vehicles;
    }

    RouteQueryResult {
        from_query: from.to_string(),
        to_query: to.to_string(),
        resolved_from,
        resolved_to,
        priority,
        recommendations,
        updated_at_wib: wib.format("%H:%M WIB").to_string(),
    }
}

#[derive(Clone, Copy)]
struct PrevHop {
    prev_node: usize,
    edge: Edge,
}

#[allow(clippy::too_many_arguments)]
fn run_dijkstra(
    graph: &TransitGraph,
    starts: &[usize],
    is_goal: &[bool],
    goal_center: Coordinate,
    r_goal_max: f64,
    peak: bool,
    profile: SearchProfile,
    dist: &mut [f64],
    prev: &mut [Option<PrevHop>],
    touched: &mut Vec<usize>,
    heap: &mut BinaryHeap<HeapItem>,
) -> Option<Vec<PrevHop>> {
    // Only reset vertices visited in previous profile run (microseconds vs full 8k memset!)
    for &idx in touched.iter() {
        dist[idx] = f64::INFINITY;
        prev[idx] = None;
    }
    touched.clear();
    heap.clear();

    let h_scale =
        graph.min_time_per_km * profile.time_w + graph.min_dist_per_km * profile.dist_w;
    let heuristic = |node: usize| -> f64 {
        let d = fast_chord_lb_km(graph.pack.stops[node].coord, goal_center);
        if d <= r_goal_max {
            0.0
        } else {
            (d - r_goal_max) * h_scale
        }
    };

    for &s in starts {
        if dist[s].is_infinite() {
            touched.push(s);
        }
        dist[s] = 0.0;
        heap.push(HeapItem {
            est_cost: heuristic(s),
            cost: 0.0,
            node: s,
            line_idx: None,
        });
    }

    let mut reached_goal: Option<usize> = None;

    while let Some(HeapItem { est_cost: _, cost, node, line_idx }) = heap.pop() {
        if cost > dist[node] + 1e-6 {
            continue;
        }
        if is_goal[node] {
            reached_goal = Some(node);
            break;
        }

        for &edge in &graph.adj[node] {
            let edge_op = edge.op();
            let edge_line = edge.line();
            if let (Some(ban), Some(op)) = (profile.disallow_op, edge_op) {
                if ban == op {
                    continue;
                }
            }

            let is_road = matches!(
                edge_op,
                Some(TransitOperator::Tj) | Some(TransitOperator::Jaklingko)
            );
            let peak_mult = if peak && is_road { 1.25 } else { 1.0 };
            let time_min = (edge.base_time_min as f64) * peak_mult;

            let switch_penalty = match (line_idx, edge_line) {
                (_, None) => 3.5,
                (Some(prev_l), Some(new_l)) if prev_l == new_l => 0.0,
                (_, Some(new_l)) => {
                    let hw = graph.pack.lines[new_l].hw.max(3);
                    (hw as f64) * 0.55 + 2.0
                }
            };

            let approx_cost_k = match (line_idx, edge_line) {
                (Some(a), Some(b)) if a == b => match edge_op {
                    Some(TransitOperator::Mrtj) => (edge.distance_km as f64) * 0.85,
                    Some(TransitOperator::Lrtjbdb) => (edge.distance_km as f64) * 0.7,
                    Some(TransitOperator::Kci) => (edge.distance_km as f64) * 0.12,
                    _ => 0.0,
                },
                (_, Some(_)) => match edge_op {
                    Some(TransitOperator::Tj) => 3.5,
                    Some(TransitOperator::Jaklingko) => 0.0,
                    Some(TransitOperator::Kci) => 3.0,
                    Some(TransitOperator::Mrtj) => 3.5,
                    Some(TransitOperator::Lrtjbdb) => 5.0,
                    _ => 2.0,
                },
                (_, None) => 0.0,
            };

            let step = (time_min + switch_penalty)
                * profile.time_w
                * (if is_road { profile.road_penalty } else { 1.0 })
                + approx_cost_k * profile.cost_w * 3.0
                + (edge.distance_km as f64) * profile.dist_w;

            let to_idx = edge.to as usize;
            let next_cost = cost + step;
            if next_cost < dist[to_idx] {
                if dist[to_idx].is_infinite() {
                    touched.push(to_idx);
                }
                dist[to_idx] = next_cost;
                prev[to_idx] = Some(PrevHop {
                    prev_node: node,
                    edge,
                });
                heap.push(HeapItem {
                    est_cost: next_cost + heuristic(to_idx),
                    cost: next_cost,
                    node: to_idx,
                    line_idx: edge_line,
                });
            }
        }
    }

    let mut cur = reached_goal?;
    let mut hops = Vec::new();
    while let Some(hop) = prev[cur] {
        hops.push(hop);
        cur = hop.prev_node;
    }
    hops.reverse();
    Some(hops)
}

fn build_recommendation_from_path(
    graph: &TransitGraph,
    hops: &[PrevHop],
    peak: bool,
    wib: DateTime<FixedOffset>,
) -> Option<RouteRecommendation> {
    if hops.is_empty() {
        return None;
    }

    let mut legs: Vec<RouteLeg> = Vec::new();
    let mut i = 0;
    while i < hops.len() {
        let Some(line_idx) = hops[i].edge.line() else {
            i += 1;
            continue;
        };

        let line = &graph.pack.lines[line_idx];
        let op = line.operator();
        let is_road = matches!(op, TransitOperator::Tj | TransitOperator::Jaklingko);
        let start_node = hops[i].prev_node;
        let first_pos = hops[i].edge.from_pos as usize;
        let mut last_pos = hops[i].edge.to_pos as usize;
        let mut end_node = hops[i].edge.to as usize;
        let mut total_dist = 0.0;
        let mut total_time = 0.0;
        let mut stops_count = 0usize;

        while i < hops.len() && hops[i].edge.line() == Some(line_idx) {
            total_dist += hops[i].edge.distance_km as f64;
            total_time +=
                (hops[i].edge.base_time_min as f64) * (if peak && is_road { 1.25 } else { 1.0 });
            last_pos = hops[i].edge.to_pos as usize;
            end_node = hops[i].edge.to as usize;
            stops_count += 1;
            i += 1;
        }

        // Exact official GTFS sub-polyline slice between boarding stop & alighting stop!
        let poly = {
            let sliced = line.slice_shape(first_pos, last_pos);
            if sliced.len() >= 2 {
                sliced
            } else {
                vec![graph.pack.stops[start_node].coord, graph.pack.stops[end_node].coord]
            }
        };

        let leg_dist_km = round1(polyline_distance_km(&poly).max(total_dist));
        let fare_idr = line.fare.unwrap_or_else(|| match op {
            TransitOperator::Kci => krl_fare_idr(leg_dist_km),
            TransitOperator::Mrtj => mrt_fare_idr(leg_dist_km),
            TransitOperator::Lrtjbdb | TransitOperator::Lrtj => lrt_fare_idr(leg_dist_km),
            TransitOperator::Tj => 3500,
            TransitOperator::Jaklingko => 0,
        });

        let hw = if peak { line.hw } else { line.hw + 3 }.max(3);
        let wait_min = (hw / 2).max(2);

        legs.push(RouteLeg {
            operator: op,
            operator_name: op.display_name().into(),
            operator_short: op.short_code().into(),
            accent_hex: op.accent_hex().into(),
            line_code: line.code.clone(),
            line_name: line.name.clone(),
            from_stop: graph.pack.stops[start_node].name.clone(),
            to_stop: graph.pack.stops[end_node].name.clone(),
            stops_count,
            duration_min: (total_time.ceil() as u32).max(2),
            wait_min,
            fare_idr,
            distance_km: leg_dist_km,
            polyline: poly,
        });
    }

    if legs.is_empty() {
        return None;
    }

    let transfers = legs.len().saturating_sub(1);
    let transfer_walk_min = (transfers as u32) * 4;
    let total_duration_min =
        legs.iter().map(|l| l.duration_min + l.wait_min).sum::<u32>() + transfer_walk_min;
    let total_fare_idr: u32 = legs.iter().map(|l| l.fare_idr).sum();
    let total_distance_km = round1(legs.iter().map(|l| l.distance_km).sum());

    let title = legs
        .iter()
        .map(|l| {
            if l.line_code.to_uppercase().starts_with(l.operator_short.as_str())
                || matches!(l.operator, TransitOperator::Tj | TransitOperator::Jaklingko)
            {
                l.line_code.clone()
            } else {
                format!("{} {}", l.operator_short, l.line_code)
            }
        })
        .collect::<Vec<_>>()
        .join(" → ");

    let summary = if transfers == 0 {
        format!(
            "Langsung {} tanpa transit ({} pemberhentian)",
            legs[0].line_name, legs[0].stops_count
        )
    } else {
        format!(
            "{}x transit via {}",
            transfers,
            legs.iter()
                .take(transfers)
                .map(|l| l.to_stop.as_str())
                .collect::<Vec<_>>()
                .join(", ")
        )
    };

    let first = &legs[0];
    let monitored_vehicle = estimate_vehicle_position(
        &first.line_code,
        &first.line_name,
        first.operator,
        &first.from_stop,
        &first.to_stop,
        (first.wait_min * 2).max(4),
        &first.polyline,
        wib,
    );

    let id = legs
        .iter()
        .map(|l| l.line_code.to_lowercase())
        .collect::<Vec<_>>()
        .join("-");

    let mut cursor = wib + Duration::minutes(legs[0].wait_min as i64);
    let depart_time_wib = cursor.format("%H:%M").to_string();
    let mut steps: Vec<ItineraryStep> = Vec::with_capacity(legs.len() * 2 + 1);

    for (idx, leg) in legs.iter().enumerate() {
        let dep = cursor.format("%H:%M").to_string();
        let arr_dt = cursor + Duration::minutes(leg.duration_min as i64);
        let arr = arr_dt.format("%H:%M").to_string();

        steps.push(ItineraryStep {
            kind: "ride".into(),
            title: format!("Naik {} ({})", leg.line_name, leg.line_code),
            detail: format!(
                "Dari {} → {} · {} pemberhentian (tunggu ~{} mnt)",
                leg.from_stop, leg.to_stop, leg.stops_count, leg.wait_min
            ),
            line_code: Some(leg.line_code.clone()),
            accent_hex: leg.accent_hex.clone(),
            depart_time: dep,
            arrive_time: arr.clone(),
            duration_min: leg.duration_min,
            fare_idr: leg.fare_idr,
        });

        cursor = arr_dt;
        if idx + 1 < legs.len() {
            let next_leg = &legs[idx + 1];
            let walk_end = cursor + Duration::minutes(4 + next_leg.wait_min as i64);
            steps.push(ItineraryStep {
                kind: "transfer".into(),
                title: format!("Transit ke {}", next_leg.from_stop),
                detail: format!(
                    "Jalan kaki 4 mnt + tunggu {} (~{} mnt)",
                    next_leg.line_code, next_leg.wait_min
                ),
                line_code: None,
                accent_hex: "#94A3B8".into(),
                depart_time: arr,
                arrive_time: walk_end.format("%H:%M").to_string(),
                duration_min: 4 + next_leg.wait_min,
                fare_idr: 0,
            });
            cursor = walk_end;
        }
    }

    let arrive_time_wib = cursor.format("%H:%M").to_string();
    if let Some(last) = legs.last() {
        steps.push(ItineraryStep {
            kind: "arrive".into(),
            title: format!("Tiba di {}", last.to_stop),
            detail: "Rute sinkron dengan trayek resmi GTFS & Commute Data API".into(),
            line_code: None,
            accent_hex: "#10B981".into(),
            depart_time: arrive_time_wib.clone(),
            arrive_time: arrive_time_wib.clone(),
            duration_min: 0,
            fare_idr: 0,
        });
    }

    Some(RouteRecommendation {
        id,
        title,
        badge: String::new(),
        summary,
        depart_time_wib,
        arrive_time_wib,
        total_duration_min,
        total_fare_idr,
        total_distance_km,
        transfers,
        overall_score: 0.0,
        time_score: 0.0,
        cost_score: 0.0,
        distance_score: 0.0,
        legs,
        steps,
        monitored_vehicle,
        live_vehicles: Vec::new(),
    })
}

fn score_and_rank(routes: &mut [RouteRecommendation], priority: RoutePriority) {
    if routes.is_empty() {
        return;
    }

    let min_time = routes.iter().map(|r| r.total_duration_min).min().unwrap_or(1) as f64;
    let max_time = routes.iter().map(|r| r.total_duration_min).max().unwrap_or(1) as f64;
    let min_cost = routes.iter().map(|r| r.total_fare_idr).min().unwrap_or(0) as f64;
    let max_cost = routes.iter().map(|r| r.total_fare_idr).max().unwrap_or(1) as f64;
    let min_dist = routes
        .iter()
        .map(|r| r.total_distance_km)
        .fold(f64::INFINITY, f64::min);
    let max_dist = routes
        .iter()
        .map(|r| r.total_distance_km)
        .fold(0.0_f64, f64::max);

    let (w_time, w_cost, w_dist) = match priority {
        RoutePriority::Balanced => (0.45, 0.35, 0.20),
        RoutePriority::Fastest => (0.70, 0.15, 0.15),
        RoutePriority::Cheapest => (0.20, 0.65, 0.15),
        RoutePriority::Shortest => (0.25, 0.20, 0.55),
    };

    for r in routes.iter_mut() {
        r.time_score = normalize_lower_is_better(r.total_duration_min as f64, min_time, max_time);
        r.cost_score = normalize_lower_is_better(r.total_fare_idr as f64, min_cost, max_cost);
        r.distance_score = normalize_lower_is_better(r.total_distance_km, min_dist, max_dist);
        r.overall_score =
            round1(r.time_score * w_time + r.cost_score * w_cost + r.distance_score * w_dist);
    }

    routes.sort_by(|a, b| {
        b.overall_score
            .partial_cmp(&a.overall_score)
            .unwrap_or(Ordering::Equal)
    });

    let fastest_id = routes
        .iter()
        .min_by_key(|r| r.total_duration_min)
        .map(|r| r.id.clone());
    let cheapest_id = routes
        .iter()
        .min_by_key(|r| r.total_fare_idr)
        .map(|r| r.id.clone());

    for (idx, r) in routes.iter_mut().enumerate() {
        if idx == 0 {
            r.badge = "Rekomendasi Utama".into();
        } else if Some(r.id.clone()) == fastest_id {
            r.badge = "Tercepat".into();
        } else if Some(r.id.clone()) == cheapest_id {
            r.badge = "Termurah".into();
        } else {
            r.badge = "Alternatif".into();
        }
    }
}

fn normalize_lower_is_better(val: f64, min: f64, max: f64) -> f64 {
    if (max - min).abs() < f64::EPSILON {
        100.0
    } else {
        round1(100.0 - ((val - min) / (max - min)) * 45.0)
    }
}

fn normalize(s: &str) -> String {
    s.to_lowercase()
        .replace("bojong gede", "bojonggede")
        .replace("st.", "")
        .replace("stasiun", "")
        .replace("halte", "")
        .replace("terminal", "")
        .replace("term.", "")
        .replace("jaklingko", "")
        .replace("indomaret", "")
        .replace("bank syariah indonesia", "")
        .replace("bank jakarta", "")
        .replace("tuku", "")
        .replace("mastercard", "")
        .replace("grab", "")
        .replace("bca", "")
        .replace("bni", "")
        .replace("tj.", "tanjung")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}
