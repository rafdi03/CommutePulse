// CommutePulse — Widget 1 (Jadwal Antar Armada di Halte) · 100% Standalone di iPhone 11 Pro (2026)
// Langsung baca https://api.commute.shiorilabs.id dari iPhone TANPA server laptop.
// Format Parameter: "Halte|armadaIdx|tema|fontPct" (tema: oled | cream | forest | glass)
const DEFAULT_PARAM = "St. Tanjung Barat|0|oled|100";
const SERVER_URL = "";
const API_BASE = "https://api.commute.shiorilabs.id";

const THEMES = {
  oled:   { bg1: "#060A14", bg2: "#0C1426", card: "#131D34", border: "#FFFFFF", bAlpha: 0.12, text: "#FFFFFF", sub: "#94A3B8", soonBg: "#10B981", soonBAlpha: 0.18, soonTxt: "#34D399" },
  cream:  { bg1: "#FDFAE6", bg2: "#F9F3D2", card: "#FFFFFF", border: "#C25E28", bAlpha: 0.45, text: "#172554", sub: "#475569", soonBg: "#DCFCE7", soonBAlpha: 0.95, soonTxt: "#15803D" },
  forest: { bg1: "#2D372C", bg2: "#212B22", card: "#374436", border: "#FFFFFF", bAlpha: 0.16, text: "#FFFFFF", sub: "#CBD5E1", soonBg: "#22C55E", soonBAlpha: 0.22, soonTxt: "#4ADE80" },
  glass:  { bg1: "#F1F5F9", bg2: "#E2E8F0", card: "#FFFFFF", border: "#FFFFFF", bAlpha: 0.85, text: "#0F172A", sub: "#475569", soonBg: "#DCFCE7", soonBAlpha: 0.95, soonTxt: "#15803D" }
};

const rawParam = (args.widgetParameter || DEFAULT_PARAM).trim();
const parts = rawParam.split("|");
const stopRaw = (parts[0] || "St. Tanjung Barat").trim();
const armadaIdx = Math.max(0, Number(parts[1] || 0));
const themeKey = THEMES[parts[2]] ? parts[2] : "oled";
const fontScale = Math.min(1.15, Math.max(0.85, (Number(parts[3] || 100) || 100) / 100));
const TH = THEMES[themeKey];

const HUB_ARMADA = {
  "tanjung barat": [
    { op: "KCI", code: "TNT", line: "B", opName: "KRL Commuter Line", stop: "St. Tanjung Barat", dir: "Bogor / Jakarta Kota", color: "#EE3D43", fare: 3000, hw: 10 },
    { op: "TJ", code: "TNT", line: "D21", opName: "TransJakarta", stop: "St. Tj. Barat 2", dir: "UI - Lebak Bulus (PP)", color: "#2563EB", fare: 3500, hw: 12 },
    { op: "TJ", code: "TNT", line: "4B", opName: "TransJakarta", stop: "St. Tj. Barat 1", dir: "Stasiun Manggarai - UI (PP)", color: "#2563EB", fare: 3500, hw: 15 },
    { op: "TJ", code: "TNT", line: "9H", opName: "TransJakarta", stop: "St. Tj. Barat 2", dir: "Pasar Minggu - Cipedak (PP)", color: "#2563EB", fare: 3500, hw: 18 }
  ],
  "fatmawati": [
    { op: "MRTJ", code: "FTM", line: "M", opName: "MRT Jakarta", stop: "MRT Fatmawati Indomaret", dir: "Bundaran HI - Lebak Bulus", color: "#0284C7", fare: 4000, hw: 8 },
    { op: "TJ", code: "FTM", line: "D21", opName: "TransJakarta", stop: "MRT Fatmawati Indomaret", dir: "UI - Lebak Bulus (PP)", color: "#2563EB", fare: 3500, hw: 12 },
    { op: "JAK", code: "FTM", line: "JAK.95", opName: "JakLingko", stop: "MRT Fatmawati Indomaret", dir: "Pasar Minggu - Lebak Bulus", color: "#059669", fare: 0, hw: 10 }
  ],
  "cipete": [
    { op: "MRTJ", code: "CPR", line: "M", opName: "MRT Jakarta", stop: "MRT Cipete Raya Tuku", dir: "Bundaran HI - Lebak Bulus", color: "#0284C7", fare: 4000, hw: 8 },
    { op: "JAK", code: "CPR", line: "JAK.95", opName: "JakLingko", stop: "St. Cipete Raya", dir: "Pasar Minggu - Lebak Bulus", color: "#059669", fare: 0, hw: 10 },
    { op: "JAK", code: "CPR", line: "JAK.31", opName: "JakLingko", stop: "MRT Cipete Raya", dir: "Blok M - Pondok Labu", color: "#059669", fare: 0, hw: 10 }
  ],
  "bojong": [
    { op: "KCI", code: "BJD", line: "B", opName: "KRL Commuter Line", stop: "St. Bojonggede", dir: "Jakarta Kota / Manggarai", color: "#EE3D43", fare: 5000, hw: 12 }
  ],
  "manggarai": [
    { op: "KCI", code: "MRI", line: "B", opName: "KRL Bogor Line", stop: "St. Manggarai", dir: "Bogor / Jakarta Kota", color: "#EE3D43", fare: 3000, hw: 6 },
    { op: "KCI", code: "MRI", line: "C", opName: "KRL Cikarang Line", stop: "St. Manggarai", dir: "Bekasi / Tanah Abang", color: "#25B8EB", fare: 3000, hw: 10 }
  ],
  "dukuh atas": [
    { op: "MRTJ", code: "DKA", line: "M", opName: "MRT Jakarta", stop: "MRT Dukuh Atas BNI", dir: "Lebak Bulus - Bundaran HI", color: "#0284C7", fare: 4000, hw: 5 },
    { op: "LRTJBDB", code: "DKA", line: "BK", opName: "LRT Jabodebek", stop: "St. LRT Dukuh Atas", dir: "Jatimulya / Harjamukti", color: "#9333EA", fare: 5000, hw: 10 }
  ]
};

function formatRp(n) { return n === 0 ? "Gratis" : "Rp " + Number(n).toLocaleString("id-ID"); }
function nowWibDate() { return new Date(Date.now() + (new Date().getTimezoneOffset() + 420) * 60000); }
function pad2(n) { return String(n).padStart(2, "0"); }
function sz(n) { return Math.round(n * fontScale); }

async function getJsonSafe(url, timeout = 3.5) {
  try { const r = new Request(url); r.timeoutInterval = timeout; return await r.loadJSON(); } catch (_) { return null; }
}

async function resolveCandidates() {
  const q = stopRaw.toLowerCase();
  const key = Object.keys(HUB_ARMADA).find(k => q.includes(k));
  if (key) return HUB_ARMADA[key];
  const stRes = await getJsonSafe(`${API_BASE}/stations`);
  const items = (stRes && stRes.data) || [];
  const match = items.find(s => (s.name || "").toLowerCase().includes(q) || (s.code || "").toLowerCase() === q);
  if (match) {
    return (match.lines || [match.operator || "KCI"]).map(lc => ({
      op: match.operator || "KCI", code: match.code, line: typeof lc === "string" ? lc : (lc.code || "B"),
      opName: match.operator || "Transit", stop: match.name, dir: "Arah Utama", color: "#2563EB", fare: 3500, hw: 10
    }));
  }
  return HUB_ARMADA["tanjung barat"];
}

async function fetchBoardForPick(pick, idx, total) {
  const wib = nowWibDate();
  const nowSecs = wib.getHours() * 3600 + wib.getMinutes() * 60 + wib.getSeconds();
  const [tt, dens] = await Promise.all([
    getJsonSafe(`${API_BASE}/stations/${pick.op}/${pick.code}/timetable`),
    getJsonSafe(`${API_BASE}/stations/${pick.op}/${pick.code}/density`)
  ]);
  let crowd = "Lancar";
  const hrs = dens && dens.data && dens.data.hours;
  if (Array.isArray(hrs)) {
    const slot = hrs.find(h => h.hour === wib.getHours());
    const maxL = slot && slot.level ? slot.level.max : 0;
    crowd = maxL >= 3 ? "Padat" : maxL === 2 ? "Agak Padat" : "Lancar";
  }
  let arrivals = [];
  const rows = (tt && Array.isArray(tt.data)) ? tt.data : [];
  if (rows.length) {
    const filtered = rows.filter(r => !r.lineCode || r.lineCode.toUpperCase() === pick.line.toUpperCase());
    const list = filtered.length ? filtered : rows;
    for (const r of list) {
      const t = r.estimatedDeparture || r.estimatedArrival;
      if (!t) continue;
      const p = t.split(":").map(Number);
      if (p.length < 2 || isNaN(p[0])) continue;
      let diff = p[0] * 3600 + p[1] * 60 + (p[2] || 0) - nowSecs;
      if (diff < -1800) diff += 86400;
      if (diff >= 0 && diff <= 14400) {
        arrivals.push({
          eta_minutes: Math.max(1, Math.ceil(diff / 60)),
          scheduled_time: `${pad2(p[0])}:${pad2(p[1])}`,
          crowd_level: crowd, fare_idr: pick.fare, boundFor: r.boundFor || pick.dir
        });
      }
    }
    arrivals.sort((a, b) => a.eta_minutes - b.eta_minutes);
  }
  if (!arrivals.length) {
    const hw = pick.hw;
    const baseMin = hw - (wib.getMinutes() % hw);
    for (let i = 0; i < 3; i++) {
      const eta = baseMin + i * hw;
      const dt = new Date(wib.getTime() + eta * 60000);
      arrivals.push({ eta_minutes: eta, scheduled_time: `${pad2(dt.getHours())}:${pad2(dt.getMinutes())}`, crowd_level: crowd, fare_idr: pick.fare });
    }
  }
  return {
    line_code: pick.line, stop_name: pick.stop,
    direction: (arrivals[0] && arrivals[0].boundFor) || pick.dir,
    accent_hex: pick.color, operator_name: pick.opName,
    mode_index: idx, total_modes: total,
    arrivals: arrivals.slice(0, 3),
    updated_at_wib: `${pad2(wib.getHours())}:${pad2(wib.getMinutes())} WIB`
  };
}

const candidates = await resolveCandidates();
const safeIdx = armadaIdx % candidates.length;
const data = SERVER_URL
  ? await getJsonSafe(`${SERVER_URL}/api/widget/stop-schedule?stop=${encodeURIComponent(stopRaw)}&idx=${safeIdx}`, 4)
  : await fetchBoardForPick(candidates[safeIdx], safeIdx, candidates.length);

// Saat Widget 1 di-tap langsung di Home Screen iPhone -> tampilkan daftar SEMUA armada di halte ini!
if (typeof config !== "undefined" && config.runsInApp && typeof UITable !== "undefined") {
  const table = new UITable();
  table.showSeparators = true;
  const hRow = new UITableRow();
  hRow.isHeader = true;
  hRow.addText(`Semua Armada di ${stopRaw}`, "Tap baris untuk salin parameter Widget");
  table.addRow(hRow);
  const allBoards = await Promise.all(candidates.map((c, i) => fetchBoardForPick(c, i, candidates.length)));
  for (const b of allBoards) {
    const r = new UITableRow();
    const etaStr = b.arrivals.map(a => `${a.eta_minutes}m (${a.scheduled_time})`).join(" · ");
    r.addText(`${b.line_code} · ${b.direction}`, etaStr);
    r.onSelect = () => {
      Pasteboard.copy(`${stopRaw}|${b.mode_index}|${themeKey}|${Math.round(fontScale * 100)}`);
    };
    table.addRow(r);
  }
  await table.present();
}

const w = new ListWidget();
const grad = new LinearGradient();
grad.colors = [new Color(TH.bg1), new Color(TH.bg2)];
grad.locations = [0, 1];
w.backgroundGradient = grad;
w.setPadding(14, 15, 14, 15);

const header = w.addStack();
header.centerAlignContent();

const badge = header.addStack();
badge.backgroundColor = new Color(data.accent_hex || "#3B82F6");
badge.cornerRadius = 8;
badge.setPadding(3, 8, 3, 8);
const badgeTxt = badge.addText(data.line_code);
badgeTxt.font = Font.blackRoundedSystemFont(sz(12));
badgeTxt.textColor = Color.white();

header.addSpacer(8);
const titleCol = header.addStack();
titleCol.layoutVertically();
const stopTxt = titleCol.addText(data.stop_name);
stopTxt.font = Font.boldRoundedSystemFont(sz(13));
stopTxt.textColor = new Color(TH.text);
stopTxt.lineLimit = 1;
const dirTxt = titleCol.addText(data.direction);
dirTxt.font = Font.regularSystemFont(sz(10));
dirTxt.textColor = new Color(TH.sub);
dirTxt.lineLimit = 1;

header.addSpacer();
const idxPill = header.addStack();
idxPill.backgroundColor = new Color(TH.card);
idxPill.cornerRadius = 8;
idxPill.setPadding(3, 7, 3, 7);
const idxTxt = idxPill.addText(`${data.mode_index + 1}/${data.total_modes}`);
idxTxt.font = Font.boldRoundedSystemFont(sz(10));
idxTxt.textColor = new Color("#38BDF8");

w.addSpacer(10);

const row = w.addStack();
row.spacing = 7;
for (const item of data.arrivals.slice(0, 3)) {
  const soon = item.eta_minutes <= 5;
  const card = row.addStack();
  card.layoutVertically();
  card.backgroundColor = soon ? new Color(TH.soonBg, TH.soonBAlpha) : new Color(TH.card);
  card.borderColor = new Color(TH.border, TH.bAlpha);
  card.borderWidth = 0.8;
  card.cornerRadius = 14;
  card.setPadding(8, 10, 8, 10);

  const eta = card.addText(`${item.eta_minutes} mnt`);
  eta.font = Font.heavyRoundedSystemFont(sz(17));
  eta.textColor = soon ? new Color(TH.soonTxt) : new Color(TH.text);

  const clock = card.addText(`${item.scheduled_time} WIB`);
  clock.font = Font.mediumMonospacedSystemFont(sz(10));
  clock.textColor = new Color(TH.sub);
}

w.addSpacer();
const footer = w.addStack();
const fareTxt = footer.addText(`${data.operator_name} · ${formatRp(data.arrivals[0]?.fare_idr ?? 0)}`);
fareTxt.font = Font.mediumSystemFont(sz(10));
fareTxt.textColor = new Color(TH.sub);
footer.addSpacer();
const upd = footer.addText(data.updated_at_wib);
upd.font = Font.mediumSystemFont(sz(10));
upd.textColor = new Color(TH.sub);

if (config.runsInWidget) {
  Script.setWidget(w);
} else {
  await w.presentMedium();
}
Script.complete();
