use std::sync::OnceLock;

use serde::Deserialize;

use crate::models::{Coordinate, TransitOperator};

static PACK_JSON: &str = include_str!("../data/transit_pack.json");

#[derive(Debug, Deserialize)]
struct RawStop(String, String, String, f64, f64);

#[derive(Debug, Deserialize)]
pub struct PackLine {
    pub id: String,
    pub code: String,
    pub name: String,
    pub op: String,
    pub color: String,
    pub fare: Option<u32>,
    pub hw: u32,
    pub stops: Vec<String>,
    pub mins: Vec<f64>,
    pub sidx: Vec<usize>,
    pub shape: Vec<[f64; 2]>,
}

#[derive(Debug)]
pub struct PackStop {
    pub code: String,
    pub name: String,
    pub operator: TransitOperator,
    pub coord: Coordinate,
}

#[derive(Debug, Deserialize)]
struct RawPack {
    stops: Vec<RawStop>,
    lines: Vec<PackLine>,
}

pub struct TransitPack {
    pub stops: Vec<PackStop>,
    pub lines: Vec<PackLine>,
}

static PACK: OnceLock<TransitPack> = OnceLock::new();

pub fn parse_op_short(s: &str) -> TransitOperator {
    match s.to_uppercase().as_str() {
        "KRL" | "KCI" => TransitOperator::Kci,
        "MRT" | "MRTJ" => TransitOperator::Mrtj,
        "JAK" | "JAKLINGKO" => TransitOperator::Jaklingko,
        "LRTJ" => TransitOperator::Lrtj,
        "LRT" | "LRTJBDB" => TransitOperator::Lrtjbdb,
        _ => TransitOperator::Tj,
    }
}

pub fn transit_pack() -> &'static TransitPack {
    PACK.get_or_init(|| {
        let raw: RawPack =
            serde_json::from_str(PACK_JSON).expect("embedded transit_pack.json must be valid");
        let stops = raw
            .stops
            .into_iter()
            .map(|r| PackStop {
                code: r.0,
                name: r.1,
                operator: parse_op_short(&r.2),
                coord: Coordinate { lat: r.3, lon: r.4 },
            })
            .collect();
        TransitPack {
            stops,
            lines: raw.lines,
        }
    })
}

impl PackLine {
    pub fn operator(&self) -> TransitOperator {
        parse_op_short(&self.op)
    }

    pub fn full_shape(&self) -> Vec<Coordinate> {
        self.shape
            .iter()
            .map(|p| Coordinate {
                lat: p[0],
                lon: p[1],
            })
            .collect()
    }

    /// Extract exact GTFS sub-polyline between stop index `a` and `b` on this line.
    pub fn slice_shape(&self, a: usize, b: usize) -> Vec<Coordinate> {
        if self.shape.is_empty() || self.sidx.is_empty() {
            return Vec::new();
        }
        let ia = self.sidx.get(a).copied().unwrap_or(0).min(self.shape.len() - 1);
        let ib = self.sidx.get(b).copied().unwrap_or(0).min(self.shape.len() - 1);
        if ia <= ib {
            self.shape[ia..=ib]
                .iter()
                .map(|p| Coordinate {
                    lat: p[0],
                    lon: p[1],
                })
                .collect()
        } else {
            self.shape[ib..=ia]
                .iter()
                .rev()
                .map(|p| Coordinate {
                    lat: p[0],
                    lon: p[1],
                })
                .collect()
        }
    }
}
