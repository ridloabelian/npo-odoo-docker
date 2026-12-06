#!/usr/bin/env bash
# ==============================================================================
# NPO ODOO DOCKER - PRODUCTION SECURITY HARDENING SCRIPT
# Inisiatif Turnkey ERP Lembaga Nirlaba Indonesia (Wakaf, Zakat & Lembaga Sosial)
# ==============================================================================
# Mengunci antarmuka database Odoo ke mode produksi penuh (list_db = False)
# atau membuka sementara (--unlock) untuk pemeliharaan database.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

cd "$PROJECT_ROOT"

usage() {
    cat <<EOF
Penggunaan: $0 [--unlock] [-h|--help]

Opsi:
  (default)   Kunci antarmuka database produksi (list_db = False)
  --unlock    Buka sementara antarmuka database (list_db = True) untuk maintenance
  -h, --help  Tampilkan bantuan ini
EOF
}

TARGET_STATE="False"
if [[ $# -gt 0 ]]; then
    case "$1" in
        --unlock)
            TARGET_STATE="True"
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "[ERROR] Argumen tidak dikenal: $1" >&2
            usage
            exit 1
            ;;
    esac
fi

ENV_FILE="$PROJECT_ROOT/.env"
ODOO_CONF="$PROJECT_ROOT/config/odoo.conf"

if [[ ! -f "$ENV_FILE" ]]; then
    echo "[ERROR] File .env tidak ditemukan. Jalankan ./init-setup.sh terlebih dahulu." >&2
    exit 1
fi

if [[ -d "$ODOO_CONF" ]]; then
    echo "[ERROR] $ODOO_CONF berupa direktori, bukan file konfigurasi yang valid." >&2
    exit 1
fi

if [[ ! -f "$ODOO_CONF" ]]; then
    echo "[ERROR] File config/odoo.conf tidak ditemukan. Jalankan ./init-setup.sh terlebih dahulu." >&2
    exit 1
fi

echo "===================================================================="
if [[ "$TARGET_STATE" == "False" ]]; then
    echo "    MENGUNCI SISTEM ODOO KE MODE PRODUKSI (list_db = False)         "
else
    echo "    MEMBUKA SEMENTARA DATABASE MANAGER (list_db = True)              "
fi
echo "===================================================================="

if grep -q "^ADMIN_PASSWORD=GantiDenganMasterPasswordOdooYangSangatKuatDanAman123!$" "$ENV_FILE"; then
    echo "[WARN] ADMIN_PASSWORD di .env masih menggunakan nilai placeholder bawaan!"
fi

# 1. Update LIST_DB di .env
if grep -q "^LIST_DB=" "$ENV_FILE"; then
    sed -i "s|^LIST_DB=.*|LIST_DB=${TARGET_STATE}|g" "$ENV_FILE"
else
    printf 'LIST_DB=%s\n' "$TARGET_STATE" >> "$ENV_FILE"
fi
echo "✓ .env berhasil diperbarui: LIST_DB=${TARGET_STATE}"

# 2. Update list_db di config/odoo.conf
if grep -q "^list_db[[:space:]]*=" "$ODOO_CONF"; then
    sed -i "s|^list_db[[:space:]]*=.*|list_db = ${TARGET_STATE}|g" "$ODOO_CONF"
else
    printf '\nlist_db = %s\n' "$TARGET_STATE" >> "$ODOO_CONF"
fi
chmod 644 "$ODOO_CONF"
echo "✓ config/odoo.conf berhasil diperbarui: list_db = ${TARGET_STATE}"

# 3. Restart container web Odoo hanya jika sedang berjalan
if command -v docker &> /dev/null && docker compose ps --services --filter "status=running" 2>/dev/null | grep -q "^web$"; then
    echo "Merestart container web Odoo agar konfigurasi keamanan baru diterapkan..."
    docker compose restart web
else
    echo "[INFO] Container web Odoo belum berjalan. Konfigurasi akan aktif saat 'docker compose up -d' dijalankan."
fi

echo "===================================================================="
if [[ "$TARGET_STATE" == "False" ]]; then
    echo "SISTEM BERHASIL DIKUNCI KE MODE PRODUKSI!"
    echo "Pemilih & manajer database (/web/database/*) kini diblokir dari publik."
else
    echo "PERHATIAN: Mode maintenance list_db = True aktif sementara!"
    echo "Jalankan kembali ./scripts/lock-production.sh segera setelah selesai."
fi
echo "===================================================================="
