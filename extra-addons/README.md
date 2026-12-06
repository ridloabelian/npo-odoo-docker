# Direktori Modul Ekosistem Nirlaba (`extra-addons`)

Direktori ini di-*mount* langsung ke dalam container Odoo pada path `/mnt/extra-addons`.

Saat Anda menjalankan `./init-setup.sh` atau `./scripts/download-modules.sh`, repositori modul yang sesuai dengan profil (`NPO_PROFILE`) akan dikloning ke subdirektori di dalam `extra-addons/` ini dan didaftarkan otomatis di `addons_path` pada `config/odoo.conf`.

---

## Struktur Ekosistem Modul

### 1. `npo-core-modules` (Fondasi Bersama Semua Profil)
- `npo_partner_id`: Master data kependudukan Indonesia (NIK, KK, NPWP 16 digit, NIB, kode wilayah Kemendagri).
- `npo_assessment`: Engine asesmen kelayakan penerima manfaat berbasis skor dan verifikasi lapangan.
- `npo_disbursement_base`: Engine standar pencairan, persetujuan berjenjang, dan pelaporan penyaluran dana/manfaat.

### 2. `waqf-odoo-modules` (Profil 1 & 4 — Sektor Wakaf / BWI)
- `waqf_core`: Pendaftaran wakif, jenis wakaf (uang, aset bergerak, tidak bergerak), Akta Ikrar Wakaf (AIW), dan Sertifikat Wakaf.
- `l10n_id_waqf_psak112`: Bagan Akun Standar (COA) PSAK 412 (sebelumnya PSAK 112), Neraca, Laporan Rincian Aset Wakaf, Laporan Aktivitas, Perubahan Aset Neto, dan Hak Nazhir 10%.
- `waqf_asset_management`: Inventarisasi tanah wakaf, sertifikasi BPN, status produktif aset, koordinat GPS, dan inspeksi berkala.
- `waqf_distribution`: Program penyaluran hasil kelolaan wakaf kepada Mauquf 'Alaih beserta Berita Acara Serah Terima (BAST).

### 3. `zakat-odoo-modules` (Profil 2 & 4 — Sektor Zakat / BAZNAS)
- `zakat_core`: Manajemen Muzakki, Mustahik (8 Asnaf BAZNAS), dan Kalkulator Nisab otomatis (Maal, Profesi, Fitrah, Pertanian).
- `l10n_id_zakat_psak109`: Bagan Akun Standar (COA) PSAK 109 (Dana Zakat, Infak/Sedekah, Amil, Non-Halal) dan Laporan Perubahan Dana.
- `zakat_distribution`: Penyaluran dana 8 asnaf (Program Konsumtif & Produktif pemberdayaan ekonomi).
- `zakat_simba_export`: Ekspor pelaporan SiMBA BAZNAS dan penerbitan Bukti Setor Zakat (BSZ) ber-QR Code.

### 4. `lks-odoo-modules` (Profil 3 & 4 — Sektor LKS / Panti Sosial / Kemensos)
- `lks_core`: Registrasi Pemerlu Pelayanan Kesejahteraan Sosial (PPKS), Buku Induk Panti, dan kapasitas asrama/kamar.
- `l10n_id_nonprofit_isak35`: Akuntansi entitas berorientasi nonlaba ISAK 35 (Laporan Posisi Keuangan, Penghasilan Komprehensif, Arus Kas).
- `lks_social_care`: Asuhan sosial klaster anak, lansia, disabilitas, monitoring tumbuh kembang dan rekam medis sosial.
- `lks_balaks_compliance`: Instrumen akreditasi Badan Akreditasi Lembaga Kesejahteraan Sosial (BALAKS) & ekspor SIKS-NG Kemensos RI.

---

## Cara Memperbarui atau Menambah Modul

### Opsi A: Menggunakan Skrip Otomatis (Direkomendasikan)
Jalankan dari root proyek:
```bash
./scripts/download-modules.sh
```

### Opsi B: Kloning Manual ke `extra-addons/`
```bash
cd extra-addons
git clone -b 20.0 https://github.com/ridloabelian/waqf-odoo-modules.git
```
Pastikan path folder tersebut tercantum di `ODOO_ADDONS_PATH` di `.env` dan `addons_path` di `config/odoo.conf`.

### Opsi C: Menambah Modul Kustom Sendiri
Letakkan folder modul Anda langsung di dalam `extra-addons/<nama_modul>/` (pastikan terdapat `__manifest__.py` dan `__init__.py`). Path `/mnt/extra-addons` sudah otomatis termasuk dalam `addons_path`.

---

## Aktivasi Modul di Antarmuka Web Odoo
1. Masuk ke Odoo sebagai **Administrator**.
2. Buka menu **Settings** -> gulir ke bawah -> klik **Activate the developer mode**.
3. Buka menu **Apps** -> klik **Update Apps List** pada navigasi atas, lalu konfirmasi.
4. Hapus filter default `Apps` di kotak pencarian, lalu cari modul yang diinginkan (misalnya `waqf`, `zakat`, `lks`, atau `psak`).
5. Klik **Activate / Install**.
