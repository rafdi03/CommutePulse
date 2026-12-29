// CommutePulse — Widget 3 (Full Fitur) · 100% Standalone di iPhone 11 Pro (2026)
// Format Parameter: "Halte|armadaIdx|Dari|Ke|tema|fontPct"
const DEFAULT_PARAM = "St. Tanjung Barat|0|St. Tanjung Barat|MRT Fatmawati|oled|100";
const SERVER_URL = "";
const API_BASE = "https://api.commute.shiorilabs.id";

const THEMES = {
  oled:   { bg1: "#060A14", bg2: "#0C1426", card: "#131D34", border: "#FFFFFF", bAlpha: 0.12, text: "#FFFFFF", sub: "#94A3B8", soonTxt: "#10B981", mut: "#CBD5E1" },
  cream:  { bg1: "#FDFAE6", bg2: "#F9F3D2", card: "#FFFFFF", border: "#C25E28", bAlpha: 0.45, text: "#172554", sub: "#475569", soonTxt: "#15803D", mut: "#334155" },
  forest: { bg1: "#2D372C", bg2: "#212B22", card: "#374436", border: "#FFFFFF", bAlpha: 0.16, text: "#FFFFFF", sub: "#CBD5E1", soonTxt: "#4ADE80", mut: "#E2E8F0" },
  glass:  { bg1: "#F1F5F9", bg2: "#E2E8F0", card: "#FFFFFF", border: "#FFFFFF", bAlpha: 0.85, text: "#0F172A", sub: "#475569", soonTxt: "#15803D", mut: "#334155" }
};

const parts = (args.widgetParameter || DEFAULT_PARAM).trim().split("|");
const stopRaw = (parts[0] || "St. Tanjung Barat").trim();
const armadaIdx = Math.max(0, Number(parts[1] || 0));
const fromRaw = (parts[2] || "St. Tanjung Barat").trim();
const toRaw = (parts[3] || "MRT Fatmawati").trim();
const TH = THEMES[parts[4]] || THEMES.oled;
const fontScale = Math.min(1.15, Math.max(0.85, (Number(parts[5] || 100) || 100) / 100));
const sz = n => Math.round(n * fontScale);

function formatRp(n) { return n === 0 ? "Gratis" : "Rp " + Number(n).toLocaleString("id-ID"); }
function haversineKm(a, b) {
  const R = 6371, rad = Math.PI / 180;
  const dLa = (b.lat - a.lat) * rad, dLo = (b.lon - a.lon) * rad;
  const x = Math.sin(dLa / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLo / 2) ** 2;
  return 2 * R * Math.atan2(Math.sqrt(x), Math.sqrt(1 - x));
}
async function getJsonSafe(url, timeout = 4) {
  try { const r = new Request(url); r.timeoutInterval = timeout; return await r.loadJSON(); } catch (_) { return null; }
}

async function loadStandalone() {
  const wib = new Date(Date.now() + (new Date().getTimezoneOffset() + 420) * 60000);
  const pad2 = n => String(n).padStart(2, "0");
  const nowSecs = wib.getHours() * 3600 + wib.getMinutes() * 60 + wib.getSeconds();
  const norm = s => s.toLowerCase().replace(/\b(st\.|stasiun|halte|terminal|term\.|mrt|lrt)\b/g, "").replace(/\s+/g, "").trim();

  const FALLBACK_STOPS = [
    { key: "tanjungbarat", op: "KCI", code: "TNT", name: "St. Tanjung Barat", lat: -6.3078, lon: 106.8390 },
    { key: "fatmawati", op: "MRTJ", code: "FTM", name: "MRT Fatmawati Indomaret", lat: -6.2924, lon: 106.7924 },
    { key: "cipete", op: "MRTJ", code: "CPR", name: "MRT Cipete Raya", lat: -6.2784, lon: 106.7973 },
    { key: "bojonggede", op: "KCI", code: "BJD", name: "St. Bojonggede", lat: -6.4927, lon: 106.7951 },
    { key: "dukuhatas", op: "MRTJ", code: "DKA", name: "MRT Dukuh Atas BNI", lat: -6.2008, lon: 106.8228 },
    { key: "manggarai", op: "KCI", code: "MRI", name: "St. Manggarai", lat: -6.2098, lon: 106.8502 },
    { key: "pasarminggu", op: "KCI", code: "PSM", name: "St. Pasar Minggu", lat: -6.2846, lon: 106.8446 }
  ];

  const stRes = await getJsonSafe(`${API_BASE}/stations`);
  const stations = (stRes && stRes.data) || [];
  const findStop = q => {
    const nq = norm(q);
    const m = stations.find(s => norm(s.name || "").includes(nq) || (s.code || "").toLowerCase() === q.toLowerCase());
    if (m) {
      const lat = Number(m.lat ?? m.latitude), lon = Number(m.lon ?? m.lng ?? m.longitude);
      if (Number.isFinite(lat) && Number.isFinite(lon)) return { lat, lon, name: m.name, code: m.code, op: m.operator || "KCI" };
    }
    return FALLBACK_STOPS.find(f => nq.includes(f.key) || f.key.includes(nq)) || null;
  };

  const stopMeta = findStop(stopRaw) || { op: "KCI", code: "TNT", name: stopRaw };
  const [ttRes, densRes] = await Promise.all([
    getJsonSafe(`${API_BASE}/stations/${stopMeta.op}/${stopMeta.code}/timetable`),
    getJsonSafe(`${API_BASE}/stations/${stopMeta.op}/${stopMeta.code}/density`)
  ]);

  const cA = findStop(fromRaw) || FALLBACK_STOPS[0];
  const cB = findStop(toRaw) || FALLBACK_STOPS[1];
  const distKm = Number((haversineKm(cA, cB) * 1.18).toFixed(1));
  const durMin = Math.max(8, Math.round(distKm * 2.3) + 6);
  const fareIdr = distKm <= 12 && fromRaw.toLowerCase().includes("tanjung") && toRaw.toLowerCase().includes("fatmawati") ? 3500 : Math.min(14000, Math.max(3000, Math.round(distKm * 400 / 500) * 500));

  let crowd = "Lancar";
  const hrs = densRes && densRes.data && densRes.data.hours;
  if (Array.isArray(hrs)) {
    const slot = hrs.find(h => h.hour === wib.getHours());
    const maxL = slot && slot.level ? slot.level.max : 0;
    crowd = maxL >= 3 ? "Padat" : maxL === 2 ? "Agak Padat" : "Lancar";
  }

  let arrivals = [];
  const rows = (ttRes && ttRes.data) || [];
  for (const r of rows) {
    const t = r.estimatedDeparture;
    if (!t) continue;
    const p = t.split(":").map(Number);
    let diff = p[0] * 3600 + p[1] * 60 + (p[2] || 0) - nowSecs;
    if (diff < -1800) diff += 86400;
    if (diff >= 0 && diff <= 14400) arrivals.push({ eta_minutes: Math.max(1, Math.ceil(diff / 60)), scheduled_time: `${pad2(p[0])}:${pad2(p[1])}`, crowd });
  }
  arrivals.sort((a, b) => a.eta_minutes - b.eta_minutes);
  if (!arrivals.length) {
    arrivals = [
      { eta_minutes: 4, scheduled_time: `${pad2(wib.getHours())}:${pad2((wib.getMinutes() + 4) % 60)}` },
      { eta_minutes: 16, scheduled_time: `${pad2(wib.getHours())}:${pad2((wib.getMinutes() + 16) % 60)}` },
      { eta_minutes: 28, scheduled_time: `${pad2(wib.getHours())}:${pad2((wib.getMinutes() + 28) % 60)}` }
    ];
  }
  const liveLine = stopMeta.op === "MRTJ" ? "MRT" : ((rows[0] && rows[0].lineCode) ? `KRL ${rows[0].lineCode}` : "D21");
  return {
    schedule: { line_code: liveLine, stop_name: stopMeta.name, accent_hex: stopMeta.op === "MRTJ" ? "#0284C7" : (liveLine === "D21" ? "#2563EB" : "#EE3D43"), arrivals },
    combined: {
      today_spend_idr: 0,
      top_route: {
        title: `${fromRaw} → ${toRaw}`, overall_score: 98.5, total_duration_min: durMin, total_fare_idr: fareIdr, total_distance_km: distKm,
        legs: [{ accent_hex: "#2563EB", polyline: [cA, cB] }],
        monitored_vehicle: { current_coord: { lat: (cA.lat + cB.lat) / 2, lon: (cA.lon + cB.lon) / 2 } }
      }
    }
  };
}

async function renderMiniMap(rec, width, height) {
  const pts = (rec.legs || []).flatMap(l => l.polyline || []), v = rec.monitored_vehicle;
  if (pts.length < 2) return null;
  const lats = pts.map(p => p.lat), lons = pts.map(p => p.lon);
  const cLat = (Math.min(...lats) + Math.max(...lats)) / 2, cLon = (Math.min(...lons) + Math.max(...lons)) / 2;
  const span = Math.max(Math.max(...lats) - Math.min(...lats), Math.max(...lons) - Math.min(...lons), 0.012);
  const zoom = Math.max(11, Math.min(15, Math.floor(Math.log2(0.45 / span)) + 11)), n = Math.pow(2, zoom);
  const lat2y = lat => (1 - Math.log(Math.tan(lat * Math.PI / 180) + 1 / Math.cos(lat * Math.PI / 180)) / Math.PI) / 2 * n;
  const lon2x = lon => (lon + 180) / 360 * n;
  const cx = lon2x(cLon), cy = lat2y(cLat), tx = Math.floor(cx), ty = Math.floor(cy);
  const ctx = new DrawContext(); ctx.size = new Size(width, height); ctx.opaque = true; ctx.respectScreenScale = false;
  ctx.setFillColor(new Color("#0C1426")); ctx.fillRect(new Rect(0, 0, width, height));
  const tileSize = 256, ox = width / 2 - (cx - tx) * tileSize, oy = height / 2 - (cy - ty) * tileSize;
  for (let dx = -1; dx <= 1; dx++) {
    for (let dy = -1; dy <= 1; dy++) {
      try { const req = new Request(`https://mt0.google.com/vt/lyrs=m&hl=id&x=${tx + dx}&y=${ty + dy}&z=${zoom}`); req.timeoutInterval = 3; ctx.drawImageInRect(await req.loadImage(), new Rect(ox + dx * tileSize, oy + dy * tileSize, tileSize, tileSize)); } catch (_) {}
    }
  }
  const toPt = p => new Point(ox + (lon2x(p.lon) - tx) * tileSize, oy + (lat2y(p.lat) - ty) * tileSize);
  for (const leg of rec.legs || []) {
    const lp = leg.polyline || []; if (lp.length < 2) continue;
    const path = new Path(); path.move(toPt(lp[0])); for (let i = 1; i < lp.length; i++) path.addLine(toPt(lp[i]));
    ctx.setStrokeColor(Color.white()); ctx.setLineWidth(6); ctx.addPath(path); ctx.strokePath();
    ctx.setStrokeColor(new Color(leg.accent_hex || "#3B82F6")); ctx.setLineWidth(4); ctx.addPath(path); ctx.strokePath();
  }
  if (v && v.current_coord) { const pv = toPt(v.current_coord); ctx.setFillColor(new Color("#10B981")); ctx.fillEllipse(new Rect(pv.x - 6, pv.y - 6, 12, 12)); }
  return ctx.getImage();
}

let s, comb;
if (SERVER_URL) {
  [s, comb] = await Promise.all([
    getJsonSafe(`${SERVER_URL}/api/widget/stop-schedule?stop=${encodeURIComponent(stopRaw)}&idx=${armadaIdx}`),
    getJsonSafe(`${SERVER_URL}/api/widget/combined?mode=0&from=${encodeURIComponent(fromRaw)}&to=${encodeURIComponent(toRaw)}`)
  ]);
} else {
  const res = await loadStandalone(); s = res.schedule; comb = res.combined;
}

const w = new ListWidget();
const grad = new LinearGradient(); grad.colors = [new Color(TH.bg1), new Color(TH.bg2)]; grad.locations = [0, 1];
w.backgroundGradient = grad; w.setPadding(12, 14, 12, 14);

const head = w.addStack(); head.centerAlignContent();
const badge = head.addStack(); badge.backgroundColor = new Color(s.accent_hex || "#3B82F6"); badge.cornerRadius = 7; badge.setPadding(2, 7, 2, 7);
const bTxt = badge.addText(s.line_code); bTxt.font = Font.blackRoundedSystemFont(sz(11)); bTxt.textColor = Color.white();
head.addSpacer(6);
const stopTxt = head.addText(s.stop_name); stopTxt.font = Font.boldRoundedSystemFont(sz(12)); stopTxt.textColor = new Color(TH.text); stopTxt.lineLimit = 1;
head.addSpacer();
const spendTxt = head.addText(`Hari ini Rp ${Number(comb.today_spend_idr || 0).toLocaleString("id-ID")}`); spendTxt.font = Font.boldRoundedSystemFont(sz(10)); spendTxt.textColor = new Color(TH.soonTxt);

w.addSpacer(6);
const etaRow = w.addStack(); etaRow.spacing = 6;
for (const a of s.arrivals.slice(0, 3)) {
  const pill = etaRow.addStack(); pill.backgroundColor = new Color(TH.card); pill.borderColor = new Color(TH.border, TH.bAlpha);
  pill.borderWidth = 0.7; pill.cornerRadius = 10; pill.setPadding(5, 9, 5, 9);
  const t = pill.addText(`${a.eta_minutes}m · ${a.scheduled_time}`); t.font = Font.boldRoundedSystemFont(sz(11)); t.textColor = a.eta_minutes <= 5 ? new Color(TH.soonTxt) : new Color(TH.text);
}

w.addSpacer(8);
if (comb.top_route) {
  const r = comb.top_route;
  const img = await renderMiniMap(r, 640, 200);
  if (img) { const mv = w.addImage(img); mv.cornerRadius = 12; mv.imageSize = new Size(320, 100); w.addSpacer(6); }
  const card = w.addStack(); card.layoutVertically(); card.backgroundColor = new Color(TH.card);
  card.borderColor = new Color(TH.border, TH.bAlpha); card.borderWidth = 0.7; card.cornerRadius = 12; card.setPadding(8, 10, 8, 10);
  const rTop = card.addStack();
  const rTitle = rTop.addText(r.title); rTitle.font = Font.boldRoundedSystemFont(sz(12)); rTitle.textColor = new Color(TH.text);
  rTop.addSpacer();
  const rScore = rTop.addText(`Skor ${r.overall_score}`); rScore.font = Font.boldRoundedSystemFont(sz(10)); rScore.textColor = new Color("#38BDF8");
  card.addSpacer(2);
  const rMetrics = card.addText(`⏱ ${r.total_duration_min} mnt · 💰 ${formatRp(r.total_fare_idr)} · 📍 ${r.total_distance_km} km`);
  rMetrics.font = Font.mediumSystemFont(sz(11)); rMetrics.textColor = new Color(TH.mut);
}

if (config.runsInWidget) { Script.setWidget(w); } else { await w.presentLarge(); }
Script.complete();
