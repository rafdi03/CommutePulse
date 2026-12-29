# CommutePulse

Aplikasi & 3 Widget transportasi publik Jabodetabek (**KRL, MRT Jakarta, TransJakarta, JakLingko, LRT**) untuk **iPhone 11 Pro**, dibangun dengan **Rust Core** agar sangat ringan, hemat memori, dan super cepat.

## 3 Widget Home Screen iPhone 11 Pro (Terhubung Langsung ke App + API)

1. **Widget 1 — Jadwal Armada di Halte Terpilih (`Small` / `Medium`)**
   - Masukkan/ketik **Halte atau Stasiun mana saja** (dari 7.978 halte resmi Jabodetabek), lalu tombol **`‹` / `›` langsung di widget Home Screen** menggeser seluruh armada yang melewati halte tersebut (`4B`, `D21`, `9H`, `KRL B`, dst.).
2. **Widget 2 — Peta Monitoring & Rekomendasi Rute (`Large`)**
   - Masukkan **Dari → Ke Tujuan** (mis. `St. Tanjung Barat → MRT Fatmawati` atau `St. Bojong Gede → MRT Cipete`), bandingkan rekomendasi moda (**Waktu Tempuh, Biaya, Jarak, Skor**) langsung di widget + pantau posisi armada pada peta rute, dan geser **`‹` / `›`** antar alternatif (`D21` ↔ `JAK95` ↔ `KRL + MRT`) atau ganti ke mode **Radar Semua Armada**.
3. **Widget 3 — Kombinasi Full Fitur (`Large`)**
   - Menggabungkan jadwal halte (`‹` / `›` armada), peta mini jalur & posisi armada, rekomendasi rute terbaik (`‹` / `›` alternatif), dan total biaya transport hari ini.

---

## Cara Atur Widget di iPhone (Sangat Simpel)

- **Layar Awal Aplikasi (`Widget Saya`)**: Saat membuka CommutePulse, halaman paling pertama langsung menampilkan **3 kartu Widget interaktif** tempat Anda mengetik **Halte**, **Dari → Ke Tujuan**, serta memilih **Gaya Tampilan (`OLED`, `Krem`, `Hutan`, `Frosted`)** — perubahan otomatis tersinkron ke semua Widget di Home Screen.
- **Atau Langsung di Home Screen (`Edit Widget`)**: Tahan lama salah satu widget → pilih **Edit Widget** untuk mengganti halte, asal, tujuan, prioritas, atau tema kapan saja.

## Build & Install `.ipa` ke iPhone

Lihat panduan langkah demi langkah lengkap di [PANDUAN_INSTALL_IPHONE.md](PANDUAN_INSTALL_IPHONE.md).
