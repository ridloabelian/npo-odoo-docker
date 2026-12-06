## Deskripsi Perubahan
<!-- Jelaskan ringkasan perubahan, perbaikan bug, atau peningkatan infrastruktur yang dilakukan -->

## Kategori Perubahan
- [ ] Docker / `docker-compose.yml` / `Dockerfile`
- [ ] Reverse Proxy (`config/Caddyfile`) & Konfigurasi Odoo (`config/odoo.conf.template`)
- [ ] Skrip Otomasi (`init-setup.sh`, `backup.sh`, `restore.sh`, `lock-production.sh`, `download-modules.sh`)
- [ ] CI/CD (`.github/workflows/ci.yml`)
- [ ] Dokumentasi (`README.md`, `extra-addons/README.md`)

## Versi Target Odoo
- [ ] Odoo 20.0 (`20.0` / `main`)
- [ ] Odoo 19.0 (`19.0`)
- [ ] Odoo 18.0 LTS (`18.0`)

## Pengujian
<!-- Pastikan seluruh pemeriksaan berikut lolos sebelum mengajukan PR -->
- [ ] `bash -n init-setup.sh scripts/*.sh` & `shellcheck -x init-setup.sh scripts/*.sh` lolos tanpa peringatan
- [ ] `docker compose config -q` & render `config/odoo.conf.template` lolos tanpa placeholder tersisa
- [ ] Validasi `config/Caddyfile` (`caddy validate`) lolos
- [ ] Build `Dockerfile` & verifikasi pustaka Python / uji backup & restore di lingkungan lokal
