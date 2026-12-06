#!/usr/bin/env bash
# ==============================================================================
# NPO ODOO DOCKER - DISASTER RECOVERY & RESTORE SCRIPT
# Inisiatif Turnkey ERP Lembaga Nirlaba Indonesia (Wakaf, Zakat & Lembaga Sosial)
# Standar: BWI (PSAK 412), BAZNAS (PSAK 109), Kemensos (ISAK 35)
# ==============================================================================
# Skrip pemulihan bencana (Disaster Recovery) 1-perintah:
# Penggunaan: ./scripts/restore.sh <path_ke_file_backup.tar.gz> [target_db_name]
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

cd "$PROJECT_ROOT"

TEMP_EXTRACT=""
cleanup() {
    if [[ -n "$TEMP_EXTRACT" && -d "$TEMP_EXTRACT" ]]; then
        rm -rf "$TEMP_EXTRACT"
    fi
}
trap cleanup EXIT

usage() {
    cat <<EOF
====================================================================
PANDUAN PEMULIHAN DATA (DISASTER RECOVERY):
Penggunaan: $0 <path_ke_file_backup.tar.gz> [target_db_name]
Contoh:     $0 backups/npo_backup_npo_production_20260924_120000.tar.gz
            $0 backups/npo_backup_npo_production_20260924_120000.tar.gz npo_staging
====================================================================
EOF
}

if [[ $# -lt 1 ]]; then
    usage
    exit 1
fi

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

BACKUP_ARCHIVE="$1"
EXPLICIT_TARGET_DB="${2:-}"

if [[ ! -f "$BACKUP_ARCHIVE" ]]; then
    echo "[ERROR] File arsip backup tidak ditemukan: $BACKUP_ARCHIVE" >&2
    exit 1
fi

# Muat konfigurasi dari .env
if [[ -f "$PROJECT_ROOT/.env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$PROJECT_ROOT/.env"
    set +a
else
    echo "[ERROR] File .env tidak ditemukan di $PROJECT_ROOT" >&2
    exit 1
fi

if ! docker compose ps --services --filter "status=running" | grep -q "^db$"; then
    echo "[ERROR] Service database (db) harus berjalan sebelum menjalankan restore!" >&2
    exit 1
fi

TEMP_EXTRACT="$PROJECT_ROOT/backups/restore_tmp_$$"
mkdir -p "$TEMP_EXTRACT"

echo "[1/5] Mengekstrak & memverifikasi integritas arsip cadangan..."
tar -xzf "$BACKUP_ARCHIVE" -C "$TEMP_EXTRACT"

if [[ ! -f "$TEMP_EXTRACT/database.sql.gz" ]] || ! gzip -t "$TEMP_EXTRACT/database.sql.gz" 2>/dev/null; then
    echo "[ERROR] Arsip backup tidak memiliki file 'database.sql.gz' yang valid!" >&2
    exit 1
fi

SOURCE_DB=""
if [[ -f "$TEMP_EXTRACT/manifest.json" ]]; then
    SOURCE_DB=$(sed -n 's/.*"database"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$TEMP_EXTRACT/manifest.json" | head -n 1 || true)
    echo "      ✓ Metadata arsip terverifikasi (database sumber: ${SOURCE_DB:-tidak diketahui})."
fi

# Tentukan nama database target
TARGET_DB=""
if [[ -n "$EXPLICIT_TARGET_DB" ]]; then
    TARGET_DB="$EXPLICIT_TARGET_DB"
elif [[ -n "$SOURCE_DB" && "$SOURCE_DB" != "postgres" ]]; then
    TARGET_DB="$SOURCE_DB"
elif [[ -n "${ODOO_DB_NAME:-}" && "${ODOO_DB_NAME}" != "postgres" ]]; then
    TARGET_DB="$ODOO_DB_NAME"
else
    echo "[ERROR] Tidak dapat menentukan nama database target." >&2
    echo "Sertakan argumen [target_db_name], misal: $0 $BACKUP_ARCHIVE npo_production" >&2
    exit 1
fi

if [[ ! "$TARGET_DB" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "[ERROR] Nama database target tidak valid: '$TARGET_DB'" >&2
    exit 1
fi

case "$TARGET_DB" in
    postgres|template0|template1)
        echo "[ERROR] Dilarang menimpa database sistem PostgreSQL ('$TARGET_DB')!" >&2
        exit 1
        ;;
esac

echo ""
echo "===================================================================="
echo "          PEMULIHAN DATA (DISASTER RECOVERY) NPO ODOO ERP           "
echo "===================================================================="
echo "Arsip Backup    : $BACKUP_ARCHIVE"
echo "Database Sumber : ${SOURCE_DB:-legacy/tidak tercatat}"
echo "Database Target : $TARGET_DB"
echo "PERINGATAN: Seluruh isi database '$TARGET_DB' dan filestore terkait"
echo "akan ditimpa dengan isi arsip di atas."
echo "===================================================================="
echo ""
read -r -p "Ketik 'YA' dengan huruf kapital untuk melanjutkan proses restore: " CONFIRM

if [[ "$CONFIRM" != "YA" ]]; then
    echo "Pemulihan data dibatalkan oleh pengguna."
    exit 0
fi

PG_USER="${POSTGRES_USER:-odoo}"

echo ""
echo "[2/5] Menghentikan service web Odoo sementara..."
docker compose stop web

echo "[3/5] Memutuskan koneksi aktif & memulihkan database PostgreSQL (${TARGET_DB})..."
docker compose exec -T -e TARGET_DB="$TARGET_DB" -e TARGET_USER="$PG_USER" db sh -c '
    set -eu
    export PGPASSWORD="${POSTGRES_PASSWORD:-}"
    psql -U "$TARGET_USER" -d postgres -v ON_ERROR_STOP=1 -c \
        "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '\''$TARGET_DB'\'' AND pid <> pg_backend_pid();" >/dev/null
    dropdb -U "$TARGET_USER" --maintenance-db=postgres --if-exists "$TARGET_DB"
    createdb -U "$TARGET_USER" --maintenance-db=postgres -O "$TARGET_USER" -E UTF8 "$TARGET_DB"
'

gunzip -c "$TEMP_EXTRACT/database.sql.gz" | \
    docker compose exec -T -e TARGET_DB="$TARGET_DB" -e TARGET_USER="$PG_USER" db sh -c '
        set -eu
        export PGPASSWORD="${POSTGRES_PASSWORD:-}"
        psql -U "$TARGET_USER" -d "$TARGET_DB" -v ON_ERROR_STOP=1 >/dev/null
    '
echo "      ✓ Database PostgreSQL '${TARGET_DB}' berhasil dipulihkan."

echo "[4/5] Memulihkan Odoo Filestore..."
if [[ -f "$TEMP_EXTRACT/filestore.tar.gz" ]] && [[ -n "$(tar -tzf "$TEMP_EXTRACT/filestore.tar.gz" 2>/dev/null)" ]]; then
    docker compose run --rm --no-deps --entrypoint "" -T -u root \
        -e SOURCE_DB="$SOURCE_DB" -e TARGET_DB="$TARGET_DB" \
        web sh -c '
            set -eu
            rm -rf /tmp/fs_restore
            mkdir -p /tmp/fs_restore /var/lib/odoo/filestore
            tar -xzf - -C /tmp/fs_restore
            if [ -n "${SOURCE_DB:-}" ] && [ -d "/tmp/fs_restore/filestore/${SOURCE_DB}" ]; then
                rm -rf "/var/lib/odoo/filestore/${TARGET_DB}"
                mv "/tmp/fs_restore/filestore/${SOURCE_DB}" "/var/lib/odoo/filestore/${TARGET_DB}"
            elif [ -d "/tmp/fs_restore/filestore" ]; then
                cp -a /tmp/fs_restore/filestore/. /var/lib/odoo/filestore/
                if [ -n "${SOURCE_DB:-}" ] && [ "$SOURCE_DB" != "$TARGET_DB" ] && [ -d "/var/lib/odoo/filestore/${SOURCE_DB}" ]; then
                    rm -rf "/var/lib/odoo/filestore/${TARGET_DB}"
                    mv "/var/lib/odoo/filestore/${SOURCE_DB}" "/var/lib/odoo/filestore/${TARGET_DB}"
                fi
            fi
            chown -R odoo:odoo /var/lib/odoo/filestore
            rm -rf /tmp/fs_restore
        ' < "$TEMP_EXTRACT/filestore.tar.gz"
    echo "      ✓ Odoo Filestore berhasil dipulihkan ke /var/lib/odoo/filestore/${TARGET_DB}."
else
    echo "      [INFO] Arsip filestore kosong; tidak ada berkas filestore yang perlu dipulihkan."
fi

echo "[5/5] Menghidupkan kembali service web Odoo..."
docker compose up -d web

echo ""
echo "===================================================================="
echo "SISTEM DAN DATA BERHASIL DIPULIHKAN DENGAN SEMPURNA!"
echo "Database Aktif : $TARGET_DB"
echo "Akses Odoo     : https://${DOMAIN_NAME:-localhost}"
echo "===================================================================="
