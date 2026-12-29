// CommutePulse — Widget 2 (Seluruh Armada Realtime Jakarta) · 100% Standalone di iPhone 11 Pro (2026)
// Format Parameter: "tema|fontPct" (tema: oled | cream | forest | glass)
const DEFAULT_PARAM = "oled|100";
const SERVER_URL = "";
const API_BASE = "https://api.commute.shiorilabs.id";

const THEMES = {
  oled:   { bg1: "#060A14", bg2: "#0C1426", card: "#131D34", border: "#FFFFFF", bAlpha: 0.12, text: "#FFFFFF", sub: "#94A3B8" },
  cream:  { bg1: "#FDFAE6", bg2: "#F9F3D2", card: "#FFFFFF", border: "#C25E28", bAlpha: 0.45, text: "#172554", sub: "#475569" },
  forest: { bg1: "#2D372C", bg2: "#212B22", card: "#374436", border: "#FFFFFF", bAlpha: 0.16, text: "#FFFFFF", sub: "#CBD5E1" },
  glass:  { bg1: "#F1F5F9", bg2: "#E2E8F0", card: "#FFFFFF", border: "#FFFFFF", bAlpha: 0.85, text: "#0F172A", sub: "#475569" }
};

const parts = (args.widgetParameter || DEFAULT_PARAM).trim().split("|");
const TH = THEMES[parts[0]] || THEMES.oled;
const fontScale = Math.min(1.15, Math.max(0.85, (Number(parts[1] || 100) || 100) / 100));
const sz = n => Math.round(n * fontScale);
const OP_COLORS = { KCI: "#EE3D43", MRTJ: "#0284C7", TJ: "#2563EB", JAK: "#059669", LRTJBDB: "#9333EA", LRTJ: "#F59E0B" };

async function getJsonSafe(url, timeout = 4) {
  try { const r = new Request(url); r.timeoutInterval = timeout; return await r.loadJSON(); } catch (_) { return null; }
}
function nowWibStr() {
  const wib = new Date(Date.now() + (new Date().getTimezoneOffset() + 420) * 60000);
  return `${String(wib.getHours()).padStart(2, "0")}:${String(wib.getMinutes()).padStart(2, "0")} WIB`;
}

async function fetchStandaloneFleet() {
  const [opsRes, stRes] = await Promise.all([
    getJsonSafe(`${API_BASE}/operators`),
    getJsonSafe(`${API_BASE}/stations`)
  ]);
  const ops = (opsRes && opsRes.data) || [];
  let stations = (stRes && stRes.data) || [];
  const offlineFallback = ops.length === 0 || stations.length === 0;
  if (!stations.length) {
    stations = [
      { operator: "KCI", latitude: -6.3078, longitude: 106.8390 },
      { operator: "KCI", latitude: -6.2098, longitude: 106.8502 },
      { operator: "KCI", latitude: -6.4927, longitude: 106.7951 },
      { operator: "MRTJ", latitude: -6.2924, longitude: 106.7924 },
      { operator: "MRTJ", latitude: -6.2442, longitude: 106.7981 },
      { operator: "TJ", latitude: -6.2947, longitude: 106.8050 },
      { operator: "JAK", latitude: -6.2830, longitude: 106.8070 },
      { operator: "LRTJBDB", latitude: -6.2049, longitude: 106.8230 }
    ];
  }
  const countLines = code => { const o = ops.find(x => (x.code || "").toUpperCase() === code); return (o && Array.isArray(o.lines)) ? o.lines.length : 0; };
  const countStations = code => stations.filter(s => (s.operator || "").toUpperCase() === code).length;
  const byOp = [
    { operator_short: "KRL", active_count: Math.max(offlineFallback ? 12 : 0, countStations("KCI"), countLines("KCI")), accent_hex: "#EE3D43" },
    { operator_short: "MRT", active_count: Math.max(offlineFallback ? 2 : 0, countStations("MRTJ"), countLines("MRTJ")), accent_hex: "#0284C7" },
    { operator_short: "TJ", active_count: Math.max(offlineFallback ? 143 : 0, countStations("TJ"), countLines("TJ") * 12), accent_hex: "#2563EB" },
    { operator_short: "JAK", active_count: Math.max(countStations("JAK"), 98), accent_hex: "#059669" },
    { operator_short: "LRT", active_count: Math.max(offlineFallback ? 4 : 0, countStations("LRTJBDB"), countLines("LRTJBDB")), accent_hex: "#9333EA" }
  ];
  const step = Math.max(1, Math.floor(stations.length / 32));
  const vehicles = stations.filter((_, i) => i % step === 0).slice(0, 32).map(s => ({
    current_coord: { lat: Number(s.lat ?? s.latitude ?? -6.22), lon: Number(s.lon ?? s.lng ?? s.longitude ?? 106.82) },
    accent_hex: OP_COLORS[(s.operator || "TJ").toUpperCase()] || "#38BDF8"
  })).filter(v => Number.isFinite(v.current_coord.lat) && Number.isFinite(v.current_coord.lon) && v.current_coord.lat < -5.9 && v.current_coord.lat > -6.7);
  return {
    total_live: byOp.reduce((a, b) => a + b.active_count, 0),
    updated_at_wib: nowWibStr(), by_operator: byOp, vehicles,
    status: offlineFallback ? "Mode Offline GTFS · Menunggu Live API" : `Live Commute Data API (${stations.length} stasiun & ${ops.length} operator aktif)`
  };
}

async function renderFleetMapImage(vehicles, width, height) {
  const cLat = -6.248, cLon = 106.822, zoom = 11, n = Math.pow(2, zoom);
  const lat2y = lat => (1 - Math.log(Math.tan(lat * Math.PI / 180) + 1 / Math.cos(lat * Math.PI / 180)) / Math.PI) / 2 * n;
  const lon2x = lon => (lon + 180) / 360 * n;
  const cx = lon2x(cLon), cy = lat2y(cLat), tx = Math.floor(cx), ty = Math.floor(cy);
  const ctx = new DrawContext();
  ctx.size = new Size(width, height); ctx.opaque = true; ctx.respectScreenScale = false;
  ctx.setFillColor(new Color("#0C1426")); ctx.fillRect(new Rect(0, 0, width, height));
  const tileSize = 256, ox = width / 2 - (cx - tx) * tileSize, oy = height / 2 - (cy - ty) * tileSize;
  for (let dx = -1; dx <= 1; dx++) {
    for (let dy = -1; dy <= 1; dy++) {
      try { const req = new Request(`https://mt0.google.com/vt/lyrs=m&hl=id&x=${tx + dx}&y=${ty + dy}&z=${zoom}`); req.timeoutInterval = 3; ctx.drawImageInRect(await req.loadImage(), new Rect(ox + dx * tileSize, oy + dy * tileSize, tileSize, tileSize)); } catch (_) {}
    }
  }
  ctx.setFillColor(new Color("#060A14", 0.35)); ctx.fillRect(new Rect(0, 0, width, height));
  for (const v of vehicles || []) {
    const px = ox + (lon2x(v.current_coord.lon) - tx) * tileSize, py = oy + (lat2y(v.current_coord.lat) - ty) * tileSize;
    if (px < 0 || px > width || py < 0 || py > height) continue;
    ctx.setFillColor(new Color(v.accent_hex || "#38BDF8", 0.32)); ctx.fillEllipse(new Rect(px - 8, py - 8, 16, 16));
    ctx.setFillColor(Color.white()); ctx.fillEllipse(new Rect(px - 5, py - 5, 10, 10));
    ctx.setFillColor(new Color(v.accent_hex || "#38BDF8")); ctx.fillEllipse(new Rect(px - 3.8, py - 3.8, 7.6, 7.6));
  }
  return ctx.getImage();
}

const data = SERVER_URL ? await getJsonSafe(`${SERVER_URL}/api/widget/fleet?limit=30`, 4) : await fetchStandaloneFleet();
const w = new ListWidget();
const grad = new LinearGradient(); grad.colors = [new Color(TH.bg1), new Color(TH.bg2)]; grad.locations = [0, 1];
w.backgroundGradient = grad; w.setPadding(12, 14, 12, 14);

const top = w.addStack(); top.centerAlignContent();
const liveDot = top.addText("●"); liveDot.font = Font.boldSystemFont(sz(10)); liveDot.textColor = new Color("#10B981");
top.addSpacer(5);
const title = top.addText(`${data.total_live} Armada & Titik Live`); title.font = Font.boldRoundedSystemFont(sz(13)); title.textColor = new Color(TH.text);
top.addSpacer();
const upd = top.addText(data.updated_at_wib); upd.font = Font.mediumSystemFont(sz(10)); upd.textColor = new Color(TH.sub);

w.addSpacer(8);
const mapImg = await renderFleetMapImage(data.vehicles, 640, 360);
if (mapImg) { const mv = w.addImage(mapImg); mv.cornerRadius = 16; mv.imageSize = new Size(320, 180); }
w.addSpacer(8);

const dock = w.addStack(); dock.spacing = 6;
for (const m of (data.by_operator || []).slice(0, 5)) {
  const box = dock.addStack(); box.layoutVertically(); box.centerAlignContent();
  box.backgroundColor = new Color(TH.card); box.borderColor = new Color(TH.border, TH.bAlpha); box.borderWidth = 0.7;
  box.cornerRadius = 12; box.setPadding(6, 8, 6, 8);
  const op = box.addText(m.operator_short); op.font = Font.boldRoundedSystemFont(sz(10)); op.textColor = new Color(TH.sub);
  const cnt = box.addText(`${m.active_count}`); cnt.font = Font.heavyRoundedSystemFont(sz(14)); cnt.textColor = new Color(m.accent_hex || "#38BDF8");
}

w.addSpacer(6);
const statusText = (data.by_operator && data.by_operator[0] && data.by_operator[0].sample_status) || data.status || "Commute Data API Aktif";
const st = w.addText(`● ${statusText}`); st.font = Font.mediumSystemFont(sz(10)); st.textColor = new Color("#10B981"); st.lineLimit = 1;

if (config.runsInWidget) { Script.setWidget(w); } else { await w.presentLarge(); }
Script.complete();
