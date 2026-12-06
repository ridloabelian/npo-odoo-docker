#!/usr/bin/env bash
# ==============================================================================
# NPO ODOO DOCKER - AUTOMATED PRODUCTION BACKUP SCRIPT
# Inisiatif Turnkey ERP Lembaga Nirlaba Indonesia (Wakaf, Zakat & Lembaga Sosial)
# Standar: BWI (PSAK 412), BAZNAS (PSAK 109), Kemensos (ISAK 35)
# ==============================================================================
# Skrip ini mencadangkan Database PostgreSQL Odoo aktual dan Filestore
# (/var/lib/odoo/filestore/<db>) ke satu arsip terenkapsulasi .tar.gz.
#
# Penggunaan:
#   ./scripts/backup.sh              # Backup ODOO_DB_NAME atau auto-discover DB Odoo
#   ./scripts/backup.sh <db_name>    # Backup database spesifik
#   ./scripts/backup.sh --all        # Backup semua database Odoo non-sistem
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

cd "$PROJECT_ROOT"

TEMP_DIR=""
cleanup() {
    if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then
        rm -rf "$TEMP_DIR"
    fi
}
trap cleanup EXIT

usage() {
    cat <<EOF
Penggunaan: $0 [db_name | --all] [-h|--help]

Opsi:
  (tanpa argumen)  Backup ODOO_DB_NAME dari .env, atau seluruh DB Odoo yang terdeteksi
  <db_name>        Backup satu database Odoo spesifik
  --all            Backup seluruh database Odoo non-sistem yang ditemukan di PostgreSQL
  -h, --help       Tampilkan bantuan ini
EOF
}

REQ_MODE="auto"
REQ_DB=""
if [[ $# -gt 0 ]]; then
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --all)
            REQ_MODE="all"
            ;;
        -*)
            echo "[ERROR] Opsi tidak dikenal: $1" >&2
            usage
            exit 1
            ;;
        *)
            REQ_MODE="single"
            REQ_DB="$1"
            ;;
    esac
fi

# Muat variabel lingkungan dari .env
if [[ -f "$PROJECT_ROOT/.env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$PROJECT_ROOT/.env"
    set +a
else
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] File .env tidak ditemukan di $PROJECT_ROOT" >&2
    exit 1
fi

PG_USER="${POSTGRES_USER:-odoo}"
PG_MAINT_DB="${POSTGRES_DB:-postgres}"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_DIR="${BACKUP_DIR:-$PROJECT_ROOT/backups}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-7}"

mkdir -p "$BACKUP_DIR"

validate_db_name() {
    local name="$1"
    if [[ ! "$name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        echo "[ERROR] Nama database tidak valid: '$name' (hanya huruf, angka, '-', '_')." >&2
        return 1
    fi
    case "$name" in
        postgres|template0|template1)
            echo "[ERROR] '$name' adalah database sistem PostgreSQL, bukan database Odoo." >&2
            return 1
            ;;
    esac
}

db_exists() {
    local name="$1"
    local found
    found=$(docker compose exec -T -e TARGET_DB="$name" -e TARGET_USER="$PG_USER" -e TARGET_MAINT_DB="$PG_MAINT_DB" db sh -c \
        'export PGPASSWORD="${POSTGRES_PASSWORD:-}"; psql -U "$TARGET_USER" -d "$TARGET_MAINT_DB" -tAc "SELECT 1 FROM pg_database WHERE datname = '\''$TARGET_DB'\'';" 2>/dev/null' || true)
    [[ "${found//$'\r'/}" == "1" ]]
}

list_odoo_dbs() {
    docker compose exec -T -e TARGET_USER="$PG_USER" -e TARGET_MAINT_DB="$PG_MAINT_DB" db sh -c \
        'export PGPASSWORD="${POSTGRES_PASSWORD:-}"; psql -U "$TARGET_USER" -d "$TARGET_MAINT_DB" -tAc "SELECT datname FROM pg_database WHERE datistemplate = false AND datname NOT IN ('\''postgres'\'', '\''$TARGET_MAINT_DB'\'') ORDER BY datname;"' | tr -d '\r' | sed '/^$/d'
}

echo "===================================================================="
echo "[$(date '+%Y-%m-%d %H:%M:%S')] Memulai proses pencadangan Odoo NPO ERP..."
echo "===================================================================="

# 1. Pengecekan container yang sedang berjalan
if ! docker compose ps --services --filter "status=running" | grep -q "^db$"; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] Service database (db) tidak berjalan!" >&2
    exit 1
fi

if ! docker compose ps --services --filter "status=running" | grep -q "^web$"; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] Service web Odoo (web) tidak berjalan!" >&2
    exit 1
fi

# 2. Tentukan daftar database Odoo target
declare -a TARGET_DBS=()

if [[ "$REQ_MODE" == "single" ]]; then
    validate_db_name "$REQ_DB"
    if ! db_exists "$REQ_DB"; then
        echo "[ERROR] Database '$REQ_DB' tidak ditemukan di PostgreSQL." >&2
        exit 1
    fi
    TARGET_DBS+=("$REQ_DB")
elif [[ "$REQ_MODE" == "all" ]]; then
    while IFS= read -r db_line; do
        [[ -n "$db_line" ]] && TARGET_DBS+=("$db_line")
    done < <(list_odoo_dbs)
else
    if [[ -n "${ODOO_DB_NAME:-}" ]]; then
        validate_db_name "$ODOO_DB_NAME"
        if db_exists "$ODOO_DB_NAME"; then
            TARGET_DBS+=("$ODOO_DB_NAME")
        else
            echo "[$(date '+%Y-%m-%d %H:%M:%S')] [WARN] ODOO_DB_NAME='${ODOO_DB_NAME}' belum ada di PostgreSQL; mencoba auto-discover..."
        fi
    fi
    if [[ ${#TARGET_DBS[@]} -eq 0 ]]; then
        while IFS= read -r db_line; do
            [[ -n "$db_line" ]] && TARGET_DBS+=("$db_line")
        done < <(list_odoo_dbs)
    fi
fi

if [[ ${#TARGET_DBS[@]} -eq 0 ]]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] Tidak ditemukan database Odoo yang dapat dibackup!" >&2
    echo "Buat database terlebih dahulu melalui /web/database/manager dan set ODOO_DB_NAME di .env." >&2
    exit 1
fi

echo "[$(date '+%Y-%m-%d %H:%M:%S')] Target database (${#TARGET_DBS[@]}): ${TARGET_DBS[*]}"

backup_one_db() {
    local DB_NAME="$1"
    validate_db_name "$DB_NAME"

    TEMP_DIR="$BACKUP_DIR/tmp_${DB_NAME}_${TIMESTAMP}_$$"
    local BACKUP_FILE="$BACKUP_DIR/npo_backup_${DB_NAME}_${TIMESTAMP}.tar.gz"
    mkdir -p "$TEMP_DIR"

    echo ""
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] --- Memproses Database: ${DB_NAME} ---"

    # Dump Database PostgreSQL (tanpa memaparkan password di argv host)
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [1/3] Mengekspor Database PostgreSQL (${DB_NAME})..."
    docker compose exec -T -e TARGET_DB="$DB_NAME" -e TARGET_USER="$PG_USER" db sh -c \
        'export PGPASSWORD="${POSTGRES_PASSWORD:-}"; pg_dump -U "$TARGET_USER" --no-owner --no-acl "$TARGET_DB"' | gzip > "$TEMP_DIR/database.sql.gz"

    if ! gzip -t "$TEMP_DIR/database.sql.gz" 2>/dev/null || [[ $(wc -c < "$TEMP_DIR/database.sql.gz") -le 32 ]]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] Database dump untuk '${DB_NAME}' kosong atau rusak!" >&2
        exit 1
    fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')]       ✓ Database berhasil diekspor ($(du -h "$TEMP_DIR/database.sql.gz" | cut -f1))"

    # Kompresi Odoo Filestore khusus DB tersebut
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [2/3] Mengarsipkan Filestore (/var/lib/odoo/filestore/${DB_NAME})..."
    if docker compose exec -T web test -d "/var/lib/odoo/filestore/${DB_NAME}"; then
        docker compose exec -T web tar -czf - -C /var/lib/odoo "filestore/${DB_NAME}" > "$TEMP_DIR/filestore.tar.gz"
    else
        echo "[$(date '+%Y-%m-%d %H:%M:%S')]       [INFO] Direktori filestore/${DB_NAME} belum ada. Menyiapkan arsip filestore kosong..."
        tar -czf "$TEMP_DIR/filestore.tar.gz" -T /dev/null
    fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')]       ✓ Filestore diarsipkan ($(du -h "$TEMP_DIR/filestore.tar.gz" | cut -f1))"

    # Manifest informasi backup
    cat <<EOF > "$TEMP_DIR/manifest.json"
{
  "system": "npo-odoo-docker",
  "format_version": "2",
  "profile": "${NPO_PROFILE:-1}",
  "odoo_image": "${ODOO_IMAGE:-odoo:20.0}",
  "timestamp": "${TIMESTAMP}",
  "database": "${DB_NAME}",
  "maintenance_db": "${PG_MAINT_DB}",
  "created_at": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
}
EOF

    # Paketkan menjadi satu arsip terenkapsulasi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [3/3] Menggabungkan arsip backup final..."
    tar -czf "$BACKUP_FILE" -C "$TEMP_DIR" database.sql.gz filestore.tar.gz manifest.json
    rm -rf "$TEMP_DIR"
    TEMP_DIR=""

    local BACKUP_SIZE
    BACKUP_SIZE=$(du -h "$BACKUP_FILE" | cut -f1)
    echo "[$(date '+%Y-%m-%d %H:%M:%S')]       ✓ File backup selesai dibuat: $BACKUP_FILE ($BACKUP_SIZE)"

    # Upload Offsite via Rclone (Jika dikonfigurasi)
    if [[ -n "${RCLONE_REMOTE:-}" ]]; then
        local DEST_PATH="${RCLONE_DEST_PATH:-NpoOdooBackups}"
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] [OFFSITE] Mengunggah backup ke (${RCLONE_REMOTE}:${DEST_PATH})..."
        if command -v rclone &> /dev/null; then
            rclone copy "$BACKUP_FILE" "${RCLONE_REMOTE}:${DEST_PATH}" --stats-one-line -v
            echo "[$(date '+%Y-%m-%d %H:%M:%S')]       ✓ Upload offsite selesai."
        else
            echo "[$(date '+%Y-%m-%d %H:%M:%S')] [WARN] Utilitas rclone belum terpasang di host VPS. Lewati upload offsite."
        fi
    fi
}

for target_db in "${TARGET_DBS[@]}"; do
    backup_one_db "$target_db"
done

# Rotasi Pencadangan Lokal (> RETENTION_DAYS hari)
echo ""
echo "[$(date '+%Y-%m-%d %H:%M:%S')] Memeriksa rotasi backup lokal (> $RETENTION_DAYS hari)..."
find "$BACKUP_DIR" -maxdepth 1 \( -name "npo_backup_*.tar.gz" -o -name "waqf_backup_*.tar.gz" \) -type f -mtime +"$RETENTION_DAYS" -delete 2>/dev/null || true

if [[ -n "${RCLONE_REMOTE:-}" ]] && command -v rclone &> /dev/null; then
    DEST_PATH="${RCLONE_DEST_PATH:-NpoOdooBackups}"
    rclone delete --min-age "${RETENTION_DAYS}d" "${RCLONE_REMOTE}:${DEST_PATH}" 2>/dev/null || true
fi

echo "===================================================================="
echo "[$(date '+%Y-%m-%d %H:%M:%S')] PENCADANGAN BERHASIL DISELESAIKAN!"
echo "===================================================================="
