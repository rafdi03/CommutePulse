# CommutePulse

Aplikasi & 3 Widget transportasi publik Jabodetabek (**KRL, MRT Jakarta, TransJakarta D21, JakLingko JAK95**) untuk **iPhone 11 Pro**, dibangun dengan **Rust Core** agar sangat ringan, hemat memori, dan super cepat.

## Struktur Proyek

```text
CommutePulse/
├── commute-core/          # Engine Rust (ETA, skoring rute Waktu/Biaya/Jarak, posisi kendaraan, Cost Tracker, C-FFI)
├── commute-server/        # Server HTTP Rust (Axum) super ringan untuk Scriptable iOS & pengujian lokal
├── ios-app/               # Aplikasi Native iOS (SwiftUI + MapKit + 3 WidgetKit + AppIntents)
│   ├── CommutePulse/          # Aplikasi utama (Jadwal, Rute & Peta, Track Biaya)
│   ├── CommutePulseWidgets/   # 3 Widget Home Screen iPhone 11 Pro
│   └── Scripts/               # Script build Rust XCFramework
├── scriptable/            # 3 Widget Scriptable iOS (bisa langsung dicoba di iPhone tanpa Xcode)
└── .github/workflows/     # Build otomatis iOS .ipa di GitHub Actions (macOS)
```

## 3 Widget yang Tersedia

1. **Widget 1 — Jadwal & Estimasi (`Small` / `Medium`)**
   - Menampilkan estimasi waktu tiba (`D21`, `JAK95`, `MRT`, `KRL`).
   - Dilengkapi tombol `<` / `>` (`AppIntents` iOS 17+) untuk geser/ganti moda langsung dari Home Screen.
2. **Widget 2 — Peta Monitoring & Rekomendasi Rute (`Large` / Full)**
   - Menampilkan peta monitoring posisi kendaraan pada rute terpilih.
   - Membandingkan rekomendasi moda (misal **St. Tanjung Barat → MRT Fatmawati**: `D21` vs `JAK95`, atau **St. Bojong Gede → MRT Cipete**: `KRL + D21 + MRT` vs `KRL + JAK95 + MRT` vs `Full Rel`) dengan penilaian **Waktu Tempuh, Biaya, dan Jarak**.
3. **Widget 3 — Kombinasi (`Large`)**
   - Menggabungkan jadwal geser Widget 1, peta mini monitoring, rekomendasi terbaik, dan ringkasan biaya transport hari ini.

---

## Cara Menjalankan di Windows (Rust Engine & Server)

```powershell
# 1. Jalankan unit test Rust core
cargo +stable-x86_64-pc-windows-gnu test --workspace

# 2. Jalankan server Rust (untuk tes API & Scriptable iPhone)
cargo +stable-x86_64-pc-windows-gnu run --release -p commute-server
```

Contoh endpoint yang langsung aktif di `http://localhost:8787`:
- `GET /api/widget/schedule?mode=0` *(0=D21, 1=JAK95, 2=MRT, 3=KRL)*
- `GET /api/widget/recommend?from=St+Tanjung+Barat&to=MRT+Fatmawati&priority=balanced`
- `GET /api/widget/recommend?from=St+Bojong+Gede&to=MRT+Cipete&priority=cheapest`
- `GET /api/widget/combined?mode=0&from=St+Tanjung+Barat&to=MRT+Fatmawati`
- `GET /api/costs` & `POST /api/costs`

---

## Cara Memasang ke iPhone 11 Pro

### Opsi A — Instan Tanpa Mac/Xcode (via Scriptable · Berdiri Sendiri)
1. Install aplikasi gratis **Scriptable** dari App Store di iPhone 11 Pro.
2. Salin 3 file di folder `scriptable/` ke Scriptable dan biarkan `SERVER_URL = ""` — Scriptable langsung mengambil data realtime dari `https://api.commute.shiorilabs.id` langsung dari iPhone tanpa butuh laptop Anda menyala.
3. *(Opsional)* Jika ingin memakai mesin routing A* penuh di server pribadi/cloud VPS, deploy dengan `Dockerfile` lalu isi `SERVER_URL = "https://domain-anda.com"`.
4. Tambahkan 3 widget Scriptable ke Home Screen iPhone 11 Pro.

### Opsi B — Native iOS App + 3 WidgetKit (.ipa via GitHub Actions · Berdiri Sendiri + Hybrid Live API)
1. Push folder `CommutePulse` ini ke repository GitHub Anda.
2. Buka tab **Actions** → jalankan workflow **Build CommutePulse iOS (.ipa)**.
3. Download artifact `CommutePulse-iOS-IPA` (`CommutePulse-unsigned.ipa`) dan pasang ke iPhone lewat **AltStore / SideStore / Sideloadly**.
4. Seluruh graph GTFS resmi (7.978 halte & 422 jalur) tertanam di `.ipa` (`CommuteCore.xcframework`) sekaligus menembak `https://api.commute.shiorilabs.id` langsung dari iPhone lewat `CommuteApiLive.swift` tanpa server laptop.
