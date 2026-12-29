# Panduan Lengkap: Upload ke GitHub, Download `.ipa`, & Pasang Aplikasi + 3 Widget di iPhone 11 Pro

Aplikasi **CommutePulse** ini **berdiri sendiri 100% di iPhone** — tidak perlu menyalakan laptop, tidak perlu Tailscale, dan tidak perlu membuka web browser. Seluruh mesin rute Rust (`7.978` halte/stasiun & `422` trayek GTFS resmi KRL, MRT, TransJakarta, JakLingko, LRT) ikut tertanam di dalam aplikasi, dan iPhone otomatis mengambil data realtime dari `https://api.commute.shiorilabs.id`.

---

## Bagian 1 · Upload Project ke GitHub (`rafdi03`) & Build File `.ipa`

Karena laptop memakai Windows, kompilasi Xcode menjadi aplikasi iOS (`.ipa`) dikerjakan otomatis dan gratis oleh server macOS milik GitHub lewat `.github/workflows/ios-build.yml`.

1. **Buat Repository Kosong di GitHub:**
   - Buka https://github.com/new (login sebagai `rafdi03`).
   - Isi **Repository name**: `CommutePulse` *(bisa Public atau Private)*.
   - **Jangan** centang "Add a README file" atau ".gitignore" (biarkan kosong) → klik **Create repository**.

2. **Push Project dari Laptop ke GitHub:**
   Buka Command Prompt / PowerShell di folder project, lalu jalankan:
   ```powershell
   cd "C:\Users\Rafdi\OneDrive\Dokumen\Kerjaan\CommutePulse"
   git push -u origin main
   ```
   *(Repo git lokal + `.gitignore` sudah disiapkan & di-commit rapi sehingga file `target/` yang besar tidak ikut ter-upload).*

3. **Jalankan Build `.ipa` Otomatis di GitHub Actions:**
   - Buka repository `https://github.com/rafdi03/CommutePulse` di browser.
   - Masuk ke tab **Actions**.
   - Klik workflow **`Build CommutePulse iOS (.ipa)`** *(jika belum jalan otomatis, klik **`Run workflow`** → **`Run workflow`**)*.
   - Tunggu ~4–6 menit sampai ikon berubah menjadi centang hijau ✅.

4. **Download File `.ipa`:**
   - Klik hasil run workflow yang sudah hijau → gulir ke paling bawah ke bagian **Artifacts**.
   - Klik **`CommutePulse-iOS-IPA`** untuk mengunduh ZIP-nya, lalu ekstrak dan Anda akan mendapat file **`CommutePulse-unsigned.ipa`**.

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

1. **Tahan area kosong di Home Screen iPhone** sampai ikon bergetar → ketuk **`+`** *(atau Edit → Add Widget)* di pojok kiri atas.
2. Cari **`CommutePulse`**, lalu tambahkan ke-3 widget ini:
   - **Widget 1 — `1. Jadwal Armada Halte` *(ukuran Small / Medium)***
     - Menampilkan jadwal & estimasi tiba (`mnt` & jam WIB) serta tarif armada.
     - **Cara ganti halte & gaya:** **Tahan Widget 1 → ketuk *Edit Widget*** → ketik & pilih **Titik Halte / Stasiun** mana saja (`St. Tanjung Barat`, `MRT Fatmawati`, `Bojonggede`, dll.) + pilih **Gaya Tampilan** (`OLED Dark 2026`, `Krem Minimal`, `Hutan Matte`, `Kaca Frosted`).
     - **Cara geser armada:** Langsung di Home Screen, ketuk tombol **`‹` / `›`** pada Widget 1 untuk bergantian melihat seluruh armada yang melewati halte tersebut (`B ↔ D21 ↔ 4B ↔ 9H`, dll.) tanpa membuka aplikasi!
   - **Widget 2 — `2. Seluruh Armada Realtime` *(ukuran Large)***
     - Menampilkan peta Jakarta gelap/terang beserta posisi titik seluruh moda (`KRL`, `MRT`, `TJ`, `JAK`, `LRT`) dan jumlah armada aktif per operator.
     - **Tahan Widget 2 → *Edit Widget*** untuk mengganti tema warna.
   - **Widget 3 — `3. Full Fitur CommutePulse` *(ukuran Large)***
     - Gabungan lengkap: jadwal halte & tombol geser `‹ / ›` + peta mini jalur GTFS resmi + rekomendasi rute terbaik (`Waktu · Biaya · Jarak` + Skor) + total pengeluaran transport hari ini.
     - **Tahan Widget 3 → *Edit Widget*** untuk memilih **Halte Jadwal**, **Dari**, **Ke Tujuan**, **Prioritas** (*Seimbang / Tercepat / Termurah / Terdekat*), dan **Gaya Tampilan**.

---

## Bagian 4 · Ringkasan Struktur Fitur Aplikasi Utama

Jika Anda mengetuk ikon aplikasi **CommutePulse** di iPhone:
- **Tab `Jadwal Halte`:** Cari halte/stasiun mana saja, geser seluruh armada yang berhenti di sana, dan lihat kepadatan/pintu keluar/transfer langsung dari `api.commute.shiorilabs.id`.
- **Tab `Rute & Peta`:** Cari rute multi-moda antar stasiun/halte mana saja di Jabodetabek dengan penilaian **Waktu, Biaya, dan Jarak**, lengkap dengan peta posisi kendaraan dan tombol **`Pilih & Catat Biaya`**.
- **Tab `Biaya`:** Rekap otomatis ongkos harian, mingguan, dan bulanan per operator.
