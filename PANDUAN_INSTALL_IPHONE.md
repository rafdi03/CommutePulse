# Panduan Lengkap: Upload ke GitHub, Download `.ipa`, & Pasang Aplikasi + 3 Widget di iPhone 11 Pro

Aplikasi **CommutePulse** ini **berdiri sendiri 100% di iPhone** — tidak perlu menyalakan laptop, tidak perlu Tailscale, dan tidak perlu membuka web browser. Seluruh mesin rute Rust (`7.978` halte/stasiun & `422` trayek GTFS resmi KRL, MRT, TransJakarta, JakLingko, LRT) ikut tertanam di dalam aplikasi, dan iPhone otomatis mengambil data realtime dari `https://api.commute.shiorilabs.id`.

---

## Bagian 1 · Download Langsung File `.ipa` dari GitHub (Sudah Selesai Di-Build!)

Build iOS `.ipa` resmi sudah berhasil dicompile otomatis lewat GitHub Actions (`2.0 MB`, sudah berisi mesin Rust + aplikasi utama + 3 WidgetKit arm64 untuk iPhone 11 Pro):

- **Download Langsung di iPhone / Laptop (Tanpa Ekstrak ZIP):**  
  👉 **`https://github.com/rafdi03/CommutePulse/releases/tag/v1.0.0`** → ketuk **`CommutePulse-unsigned.ipa`**  
  *(File hasil unduhan juga sudah tersimpan siap pakai di laptop Anda: `release-out\CommutePulse-unsigned.ipa`)*

- **Jika Nanti Ingin Build Ulang Setelah Mengubah Kode:**
  1. Push perubahan ke GitHub (`git push origin main`).
  2. Buka `https://github.com/rafdi03/CommutePulse/actions` → workflow **`Build CommutePulse iOS (.ipa)`** → unduh artifact **`CommutePulse-iOS-IPA`**.

---

## Bagian 2 · Cara Install `.ipa` di iPhone 11 Pro (Gratis Tanpa Akun Developer Berbayar)

Pilih **salah satu** dari dua aplikasi pemasang gratis berikut:

### Opsi 1 (Paling Praktis): Pakai **SideStore** *(Refresh otomatis lewat Wi-Fi tanpa colok PC)*
1. Pasang **SideStore** di iPhone 11 Pro ikuti panduan singkat dari https://sidestore.io (cukup sekali colok ke Windows di awal menggunakan *AltServer*).
2. Kirim file `CommutePulse-unsigned.ipa` ke iPhone (via AirDrop / iCloud / WhatsApp / Files).
3. Di iPhone, buka **Settings → Privacy & Security → Developer Mode → ON** *(restart iPhone jika diminta)*.
4. Buka aplikasi **SideStore** → tab **My Apps** → ketuk tanda **`+`** di kiri atas → pilih **`CommutePulse-unsigned.ipa`**.
5. Tunggu proses instalasi selesai → ikon **CommutePulse** langsung muncul di Home Screen iPhone Anda!

### Opsi 2 (Via Kabel USB Windows): Pakai **Sideloadly**
1. Unduh & install **Sideloadly** (https://sideloadly.io) dan **iTunes (non-Microsoft Store version)** + **iCloud** di Windows.
2. Colok iPhone 11 Pro ke laptop dengan kabel Lightning → pilih **Trust This Computer** di iPhone.
3. Buka Sideloadly → seret **`CommutePulse-unsigned.ipa`** ke Sideloadly → masukkan Apple ID Anda → klik **Start**.
4. Di iPhone, buka **Settings → General → VPN & Device Management** → ketuk Apple ID Anda → pilih **Trust**.

---

## Bagian 3 · Cara Pasang & Atur 3 Widget di Home Screen iPhone 11 Pro

Setelah aplikasi **CommutePulse** terinstall (buka sekali saja agar izin jaringan & App Group aktif), Anda langsung bisa memasang ke-3 widget ke Home Screen:

1. **Atur langsung dari Layar Awal Aplikasi (`Widget Saya`):**
   Begitu aplikasi **CommutePulse** dibuka, halaman pertama langsung menampilkan **3 kartu Widget** persis seperti di Home Screen:
   - **Kartu Widget 1:** Ketik **Halte / Stasiun** mana saja (otomatis autocomplete) → langsung muncul semua armada lewat halte itu untuk digeser (`‹` / `›`).
   - **Kartu Widget 2:** Ketik **Dari** & **Ke Tujuan** + prioritas (*Terbaik / Tercepat / Termurah / Terdekat*) → langsung muncul **peta posisi armada + perbandingan rute** (`Waktu · Biaya · Jarak`).
   - **Kartu Widget 3:** Gabungan keduanya + total biaya hari ini — semua perubahan otomatis tersinkron ke Home Screen iPhone!

2. **Pasang ke-3 Widget ke Home Screen:**
   Tahan area kosong di Home Screen iPhone sampai ikon bergetar → ketuk **`+`** di pojok kiri atas → cari **`CommutePulse`**, lalu tambahkan:
   - **Widget 1 — `1. Jadwal Armada Halte` *(Small / Medium)***: Tap **`‹` / `›`** langsung di widget Home Screen untuk geser seluruh armada di halte pilihan. Tahan → *Edit Widget* untuk mengunci ke halte lain.
   - **Widget 2 — `2. Peta Monitoring & Rekomendasi Rute` *(Large)***: Menampilkan peta posisi armada di rute terpilih (`Dari → Ke`), perbandingan **Waktu, Biaya, Jarak**, serta tombol **`‹` / `›`** langsung di widget untuk geser antar rute alternatif (`D21 ↔ JAK95 ↔ KRL+MRT`).
   - **Widget 3 — `3. Full Fitur CommutePulse` *(Large)***: Bisa gonta-ganti baik armada halte (`‹` / `›` di atas) maupun alternatif rute & peta (`‹` / `›` di bawah) + pantau total ongkos hari ini.

---

## Bagian 4 · Ringkasan Struktur Fitur Aplikasi Utama

Jika Anda mengetuk ikon aplikasi **CommutePulse** di iPhone:
- **Tab `Jadwal Halte`:** Cari halte/stasiun mana saja, geser seluruh armada yang berhenti di sana, dan lihat kepadatan/pintu keluar/transfer langsung dari `api.commute.shiorilabs.id`.
- **Tab `Rute & Peta`:** Cari rute multi-moda antar stasiun/halte mana saja di Jabodetabek dengan penilaian **Waktu, Biaya, dan Jarak**, lengkap dengan peta posisi kendaraan dan tombol **`Pilih & Catat Biaya`**.
- **Tab `Biaya`:** Rekap otomatis ongkos harian, mingguan, dan bulanan per operator.
