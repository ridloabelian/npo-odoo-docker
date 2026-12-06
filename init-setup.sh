#!/usr/bin/env bash
# ==============================================================================
# NPO ODOO DOCKER - INITIAL SETUP & PROVISIONING WIZARD
# Inisiatif Turnkey ERP Lembaga Nirlaba Indonesia (Wakaf, Zakat & Lembaga Sosial)
# Standar: BWI (PSAK 412), BAZNAS (PSAK 109), Kemensos (ISAK 35)
# ==============================================================================
set -euo pipefail

# Pewarnaan Output Terminal
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

usage() {
    cat <<EOF
Penggunaan: $0 [--profile <1|2|3|4>] [-h|--help]

Opsi:
  --profile <1|2|3|4>  Pilih profil sektor tanpa prompt interaktif:
                       1 = Sektor Wakaf (BWI - PSAK 412)
                       2 = Sektor Zakat & Donasi (BAZNAS - PSAK 109)
                       3 = Sektor LKS / Panti Sosial (Kemensos - ISAK 35)
                       4 = Yayasan Terpadu / All-in-One
  -h, --help           Tampilkan bantuan ini
EOF
}

SELECTED_PROFILE="${NPO_PROFILE:-}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --profile)
            if [[ $# -lt 2 || -z "${2:-}" ]]; then
                echo -e "${RED}[ERROR] Opsi --profile membutuhkan argumen [1|2|3|4].${NC}" >&2
                usage
                exit 1
            fi
            SELECTED_PROFILE="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo -e "${RED}[ERROR] Argumen tidak dikenal: $1${NC}" >&2
            usage
            exit 1
            ;;
    esac
done

echo -e "${GREEN}======================================================================${NC}"
echo -e "${BOLD}${CYAN}      NPO ODOO DOCKER - TURNKEY INSTALLATION & PROVISIONING          ${NC}"
echo -e "${PURPLE}  Sistem ERP Terpadu Nirlaba Indonesia (Wakaf, Zakat & Sosial/LKS)   ${NC}"
echo -e "${YELLOW}  Standar: BWI (PSAK 412) x BAZNAS (PSAK 109) x Kemensos (ISAK 35)   ${NC}"
echo -e "${GREEN}======================================================================${NC}"
echo ""

# ------------------------------------------------------------------------------
# 1. Pengecekan Hak Akses Root / Sudo
# ------------------------------------------------------------------------------
if [[ $EUID -ne 0 ]]; then
    echo -e "${YELLOW}[PERINGATAN] Anda tidak menjalankan skrip ini sebagai root.${NC}"
    echo -e "${YELLOW}Konfigurasi Swap File 2 GB memerlukan akses root/sudo jika RAM < 8 GB.${NC}"
    echo ""
fi

# ------------------------------------------------------------------------------
# 2. Pengecekan Docker, Docker Compose v2 & Git
# ------------------------------------------------------------------------------
echo -e "${BLUE}[1/6] Memeriksa Kesiapan Docker, Docker Compose v2 & Git...${NC}"

if ! command -v docker &> /dev/null; then
    echo -e "${RED}[ERROR] Docker belum terpasang di VPS ini!${NC}"
    echo -e "${YELLOW}Silakan pasang Docker Engine resmi terlebih dahulu:${NC}"
    echo -e "  curl -fsSL https://get.docker.com | sh"
    echo -e "  sudo usermod -aG docker \$USER"
    exit 1
fi

if ! docker compose version &> /dev/null; then
    echo -e "${RED}[ERROR] Docker Compose (v2) belum terpasang atau plugin compose tidak ditemukan!${NC}"
    echo -e "${YELLOW}Silakan pasang plugin docker-compose-plugin:${NC}"
    echo -e "  sudo apt-get update && sudo apt-get install -y docker-compose-plugin"
    exit 1
fi

if ! command -v git &> /dev/null; then
    echo -e "${RED}[ERROR] Git belum terpasang di VPS ini!${NC}"
    echo -e "${YELLOW}Silakan pasang Git terlebih dahulu: sudo apt-get install -y git${NC}"
    exit 1
fi

echo -e "  ${GREEN}✓ Docker terdeteksi:${NC} $(docker --version)"
echo -e "  ${GREEN}✓ Docker Compose terdeteksi:${NC} $(docker compose version)"
echo -e "  ${GREEN}✓ Git terdeteksi:${NC} $(git --version)"

# ------------------------------------------------------------------------------
# 3. Pengecekan & Pembuatan Swap File 2 GB (Jika RAM Server < 8 GB)
# ------------------------------------------------------------------------------
echo ""
echo -e "${BLUE}[2/6] Memeriksa Kapasitas RAM & Alokasi Swap Memory Server...${NC}"

TOTAL_RAM_MB=$(free -m | awk '/^Mem:/ {print $2}')
SWAP_SIZE_MB=$(free -m | awk '/^Swap:/ {print $2}')

echo -e "  - Total RAM Terdeteksi: ${CYAN}${TOTAL_RAM_MB} MB${NC}"
echo -e "  - Total Swap Terdeteksi: ${CYAN}${SWAP_SIZE_MB} MB${NC}"

if [[ "$TOTAL_RAM_MB" -lt 8192 ]]; then
    echo -e "  ${YELLOW}! RAM server < 8 GB (${TOTAL_RAM_MB} MB). Memeriksa alokasi Swap...${NC}"
    if [[ "$SWAP_SIZE_MB" -lt 2048 ]]; then
        echo -e "  ${YELLOW}! Swap saat ini ${SWAP_SIZE_MB} MB (< 2048 MB). Menyiapkan Swap 2 GB...${NC}"
        if [[ $EUID -eq 0 ]]; then
            echo -e "  ${BLUE}→ Membuat Swap File 2 GB di /swapfile demi stabilitas proses Odoo...${NC}"
            if [[ ! -f /swapfile ]]; then
                fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
                chmod 600 /swapfile
                mkswap /swapfile
                swapon /swapfile
                if ! grep -q '^/swapfile ' /etc/fstab 2>/dev/null; then
                    echo '/swapfile none swap sw 0 0' >> /etc/fstab
                fi
                sysctl -w vm.swappiness=10 >/dev/null 2>&1 || true
                if [[ -d /etc/sysctl.d ]]; then
                    echo 'vm.swappiness=10' > /etc/sysctl.d/99-npo-odoo.conf
                elif [[ -f /etc/sysctl.conf ]] && ! grep -q '^vm\.swappiness' /etc/sysctl.conf; then
                    echo 'vm.swappiness=10' >> /etc/sysctl.conf
                fi
                echo -e "  ${GREEN}✓ Swap File 2 GB berhasil dibuat, diaktifkan, dan didaftarkan.${NC}"
            else
                echo -e "  ${YELLOW}! /swapfile sudah ada namun belum aktif penuh. Menjalankan swapon...${NC}"
                chmod 600 /swapfile
                swapon /swapfile 2>/dev/null || true
                echo -e "  ${GREEN}✓ /swapfile diaktifkan.${NC}"
            fi
        else
            echo -e "  ${RED}! Gagal membuat swap otomatis karena membutuhkan akses root/sudo.${NC}"
            echo -e "  ${YELLOW}  Jalankan perintah berikut secara manual dengan sudo:${NC}"
            echo -e "  sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile"
        fi
    else
        echo -e "  ${GREEN}✓ Alokasi Swap mencukupi:${NC} ${SWAP_SIZE_MB} MB (>= 2048 MB)"
    fi
else
    echo -e "  ${GREEN}✓ RAM server memadai (>= 8 GB). Alokasi swap bersifat opsional.${NC}"
fi

# ------------------------------------------------------------------------------
# 4. Menu Interaktif Pemilihan Profil Sistem Nirlaba
# ------------------------------------------------------------------------------
echo ""
echo -e "${BLUE}[3/6] Pemilihan Profil Ekosistem Nirlaba...${NC}"

if [[ -z "$SELECTED_PROFILE" ]]; then
    echo -e "${CYAN}----------------------------------------------------------------------${NC}"
    echo -e "${BOLD}Pilih Profil Sistem Nirlaba Anda:${NC}"
    echo -e "  ${GREEN}[1] Sektor Wakaf (Badan Wakaf Indonesia - PSAK 412)${NC}"
    echo -e "      -> Mengunduh: npo-core-modules + waqf-odoo-modules"
    echo -e "  ${GREEN}[2] Sektor Zakat & Donasi (BAZNAS - PSAK 109)${NC}"
    echo -e "      -> Mengunduh: npo-core-modules + zakat-odoo-modules"
    echo -e "  ${GREEN}[3] Sektor Lembaga Kesejahteraan Sosial / Panti (Kemensos - ISAK 35)${NC}"
    echo -e "      -> Mengunduh: npo-core-modules + lks-odoo-modules"
    echo -e "  ${GREEN}[4] Yayasan Terpadu / All-in-One (Wakaf + Zakat + LKS)${NC}"
    echo -e "      -> Mengunduh seluruh ekosistem modul ke ./extra-addons"
    echo -e "${CYAN}----------------------------------------------------------------------${NC}"

    while true; do
        read -r -p "Masukkan pilihan profil [1/2/3/4] (default: 1): " USER_CHOICE
        USER_CHOICE="${USER_CHOICE:-1}"
        case "$USER_CHOICE" in
            1|2|3|4)
                SELECTED_PROFILE="$USER_CHOICE"
                break
                ;;
            *)
                echo -e "${RED}Pilihan tidak valid! Masukkan angka 1, 2, 3, atau 4.${NC}"
                ;;
        esac
    done
fi

case "$SELECTED_PROFILE" in
    1)
        PROFILE_LABEL="Sektor Wakaf (BWI - PSAK 412)"
        REQUIRED_REPOS=("npo-core-modules" "waqf-odoo-modules")
        ADDONS_PATH="/mnt/extra-addons/npo-core-modules,/mnt/extra-addons/waqf-odoo-modules,/mnt/extra-addons,/usr/lib/python3/dist-packages/odoo/addons"
        ;;
    2)
        PROFILE_LABEL="Sektor Zakat & Donasi (BAZNAS - PSAK 109)"
        REQUIRED_REPOS=("npo-core-modules" "zakat-odoo-modules")
        ADDONS_PATH="/mnt/extra-addons/npo-core-modules,/mnt/extra-addons/zakat-odoo-modules,/mnt/extra-addons,/usr/lib/python3/dist-packages/odoo/addons"
        ;;
    3)
        PROFILE_LABEL="Sektor Lembaga Kesejahteraan Sosial / Panti (Kemensos - ISAK 35)"
        REQUIRED_REPOS=("npo-core-modules" "lks-odoo-modules")
        ADDONS_PATH="/mnt/extra-addons/npo-core-modules,/mnt/extra-addons/lks-odoo-modules,/mnt/extra-addons,/usr/lib/python3/dist-packages/odoo/addons"
        ;;
    4)
        PROFILE_LABEL="Yayasan Terpadu / All-in-One (Wakaf + Zakat + LKS)"
        REQUIRED_REPOS=("npo-core-modules" "waqf-odoo-modules" "zakat-odoo-modules" "lks-odoo-modules")
        ADDONS_PATH="/mnt/extra-addons/npo-core-modules,/mnt/extra-addons/waqf-odoo-modules,/mnt/extra-addons/zakat-odoo-modules,/mnt/extra-addons/lks-odoo-modules,/mnt/extra-addons,/usr/lib/python3/dist-packages/odoo/addons"
        ;;
    *)
        echo -e "${RED}[ERROR] Profil tidak dikenali: $SELECTED_PROFILE${NC}"
        exit 1
        ;;
esac

echo -e "  ${GREEN}✓ Profil Aktif:${NC} ${BOLD}${PROFILE_LABEL}${NC}"

# ------------------------------------------------------------------------------
# 5. Konfigurasi .env & Pembuatan Password Acak Kuat
# ------------------------------------------------------------------------------
echo ""
echo -e "${BLUE}[4/6] Menyiapkan Variabel Lingkungan (.env)...${NC}"

generate_strong_password() {
    local raw
    if command -v openssl &> /dev/null; then
        raw=$(openssl rand -base64 48 | tr -dc 'a-zA-Z0-9')
    else
        raw=$(dd if=/dev/urandom bs=256 count=1 2>/dev/null | LC_ALL=C tr -dc 'a-zA-Z0-9')
    fi
    printf '%s' "${raw:0:24}"
}

escape_sed_repl() {
    printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}

ENV_FILE=".env"
ENV_EXAMPLE=".env.example"

set_env_var() {
    local key="$1"
    local val="$2"
    local escaped
    escaped=$(escape_sed_repl "$val")
    if grep -q "^${key}=" "$ENV_FILE"; then
        sed -i "s|^${key}=.*|${key}=${escaped}|g" "$ENV_FILE"
    else
        printf '%s=%s\n' "$key" "$val" >> "$ENV_FILE"
    fi
}

IS_NEW_ENV=false
if [[ ! -f "$ENV_FILE" ]]; then
    if [[ -f "$ENV_EXAMPLE" ]]; then
        cp "$ENV_EXAMPLE" "$ENV_FILE"
        chmod 600 "$ENV_FILE"
        IS_NEW_ENV=true
        echo -e "  ${GREEN}✓ File .env berhasil dibuat dari template .env.example (chmod 600)${NC}"
    else
        echo -e "${RED}[ERROR] File .env.example tidak ditemukan!${NC}"
        exit 1
    fi
else
    chmod 600 "$ENV_FILE"
fi

# Generate Password Acak Kuat jika masih placeholder
RAND_DB_PASS=$(generate_strong_password)
RAND_ADMIN_PASS=$(generate_strong_password)

if grep -q "^POSTGRES_PASSWORD=GantiDenganPasswordDatabaseYangSangatKuatDanAman123!$" "$ENV_FILE"; then
    set_env_var "POSTGRES_PASSWORD" "$RAND_DB_PASS"
    echo -e "  ${GREEN}✓ Generated Password Database PostgreSQL yang kuat secara otomatis.${NC}"
fi

if grep -q "^ADMIN_PASSWORD=GantiDenganMasterPasswordOdooYangSangatKuatDanAman123!$" "$ENV_FILE"; then
    set_env_var "ADMIN_PASSWORD" "$RAND_ADMIN_PASS"
    echo -e "  ${GREEN}✓ Generated Odoo Master Admin Password yang kuat secara otomatis.${NC}"
fi

# Auto-tuning ODOO_WORKERS hanya saat pembuatan .env baru
if [[ "$IS_NEW_ENV" == "true" ]]; then
    CPU_CORES=$(nproc 2>/dev/null || echo "2")
    if [[ ! "$CPU_CORES" =~ ^[0-9]+$ || "$CPU_CORES" -lt 1 ]]; then
        CPU_CORES=2
    fi
    IDEAL_WORKERS=$(( CPU_CORES * 2 + 1 ))
    RAM_CAP_WORKERS=$(( TOTAL_RAM_MB / 768 ))
    if [[ "$RAM_CAP_WORKERS" -lt 2 ]]; then
        RAM_CAP_WORKERS=2
    fi
    AUTO_WORKERS=$(( IDEAL_WORKERS < RAM_CAP_WORKERS ? IDEAL_WORKERS : RAM_CAP_WORKERS ))
    if [[ "$AUTO_WORKERS" -lt 2 ]]; then
        AUTO_WORKERS=2
    elif [[ "$AUTO_WORKERS" -gt 17 ]]; then
        AUTO_WORKERS=17
    fi
    set_env_var "ODOO_WORKERS" "$AUTO_WORKERS"
    echo -e "  ${GREEN}✓ Auto-tuned ODOO_WORKERS:${NC} ${AUTO_WORKERS} (${CPU_CORES} vCPU, ${TOTAL_RAM_MB} MB RAM)"
fi

# Update Profil & Addons Path di .env
set_env_var "NPO_PROFILE" "$SELECTED_PROFILE"
set_env_var "ODOO_ADDONS_PATH" "$ADDONS_PATH"

# Muat variabel dari .env sebelum menyinkronkan modul (MODULES_BRANCH, *_REPO, dll.)
set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

# ------------------------------------------------------------------------------
# 6. Unduh / Sinkronkan Ekosistem Modul ke ./extra-addons
# ------------------------------------------------------------------------------
echo ""
echo -e "${BLUE}[5/6] Mengunduh & Menyiapkan Modul untuk ${PROFILE_LABEL}...${NC}"

mkdir -p ./extra-addons ./backups ./config

# Bersihkan symlink warisan di tingkat atas ./extra-addons (jika ada)
find ./extra-addons -maxdepth 1 -type l -delete 2>/dev/null || true

get_repo_url() {
    local repo_name="$1"
    case "$repo_name" in
        npo-core-modules)
            printf '%s' "${NPO_CORE_REPO:-https://github.com/ridloabelian/npo-core-modules.git}"
            ;;
        waqf-odoo-modules)
            printf '%s' "${WAQF_MODULES_REPO:-https://github.com/ridloabelian/waqf-odoo-modules.git}"
            ;;
        zakat-odoo-modules)
            printf '%s' "${ZAKAT_MODULES_REPO:-https://github.com/ridloabelian/zakat-odoo-modules.git}"
            ;;
        lks-odoo-modules)
            printf '%s' "${LKS_MODULES_REPO:-https://github.com/ridloabelian/lks-odoo-modules.git}"
            ;;
        *)
            printf 'https://github.com/ridloabelian/%s.git' "$repo_name"
            ;;
    esac
}

sync_repo() {
    local REPO_NAME="$1"
    local REPO_URL
    REPO_URL=$(get_repo_url "$REPO_NAME")
    local TARGET_DIR="./extra-addons/${REPO_NAME}"
    local LOCAL_SOURCE="./${REPO_NAME}"
    local PRIMARY_BRANCH="${MODULES_BRANCH:-20.0}"
    local -a CANDIDATE_BRANCHES=("$PRIMARY_BRANCH")
    local b

    for b in "19.0" "main"; do
        if [[ "$b" != "$PRIMARY_BRANCH" ]]; then
            CANDIDATE_BRANCHES+=("$b")
        fi
    done

    echo -e "  ${CYAN}→ Memproses repositori modul:${NC} ${BOLD}${REPO_NAME}${NC}"

    # 1. Jika direktori sumber lokal tersedia di project root
    if [[ -d "$LOCAL_SOURCE" ]]; then
        echo -e "    Menggunakan sumber lokal: ${LOCAL_SOURCE}"
        rm -rf "$TARGET_DIR"
        cp -r "$LOCAL_SOURCE" "$TARGET_DIR"
        return 0
    fi

    # 2. Jika sudah ada git repo di target
    if [[ -d "$TARGET_DIR/.git" ]]; then
        if [[ -n "$(git -C "$TARGET_DIR" status --porcelain 2>/dev/null)" ]]; then
            echo -e "    ${YELLOW}[WARN] Working tree ${TARGET_DIR} memiliki perubahan lokal; lewati update otomatis.${NC}"
            return 0
        fi

        echo -e "    Memperbarui modul via shallow fetch..."
        local updated=false
        for b in "${CANDIDATE_BRANCHES[@]}"; do
            if git -C "$TARGET_DIR" fetch --depth 1 origin "$b" 2>/dev/null; then
                git -C "$TARGET_DIR" checkout -B "$b" FETCH_HEAD >/dev/null 2>&1
                echo -e "    ${GREEN}✓ Modul ${REPO_NAME} diperbarui ke branch ${b}.${NC}"
                updated=true
                break
            fi
        done
        if [[ "$updated" != "true" ]]; then
            echo -e "    ${YELLOW}[WARN] Gagal mengambil pembaruan remote untuk ${REPO_NAME}; mempertahankan versi lokal.${NC}"
        fi
        return 0
    fi

    # 3. Kloning baru dari remote git (dengan fallback branch berurutan)
    echo -e "    Mengunduh dari remote: ${REPO_URL} (branch target: ${PRIMARY_BRANCH})..."
    local cloned=false
    for b in "${CANDIDATE_BRANCHES[@]}"; do
        if git clone --branch "$b" --depth 1 "$REPO_URL" "$TARGET_DIR" 2>/dev/null; then
            echo -e "    ${GREEN}✓ Kloning modul ${REPO_NAME} (branch ${b}) berhasil.${NC}"
            cloned=true
            break
        fi
    done

    if [[ "$cloned" != "true" ]]; then
        echo -e "    ${YELLOW}[WARN] Repositori remote ${REPO_URL} tidak dapat diakses saat ini. Menyiapkan direktori kosong fallback.${NC}"
        mkdir -p "$TARGET_DIR"
    fi
}

for repo in "${REQUIRED_REPOS[@]}"; do
    sync_repo "$repo"
done

# Set izin akses direktori secara aman (tidak menandai file Python/XML sebagai executable)
chmod -R a+rX ./extra-addons
chmod 755 ./config ./scripts
chmod 644 ./config/Caddyfile ./config/odoo.conf.template
chmod -R 700 ./backups
chmod +x ./scripts/*.sh

echo -e "  ${GREEN}✓ Ekosistem modul berhasil disiapkan di ./extra-addons${NC}"

# ------------------------------------------------------------------------------
# 7. Sinkronisasi config/odoo.conf dari config/odoo.conf.template
# ------------------------------------------------------------------------------
echo ""
echo -e "${BLUE}[6/6] Mengonfigurasi config/odoo.conf...${NC}"

if [[ -d "config/odoo.conf" ]]; then
    echo -e "${RED}[ERROR] 'config/odoo.conf' berupa direktori (kemungkinan terbuat otomatis oleh Docker sebelum setup).${NC}"
    echo -e "${YELLOW}Hapus direktori tersebut terlebih dahulu lalu jalankan ulang setup:${NC}"
    echo -e "  rm -rf config/odoo.conf && ./init-setup.sh --profile ${SELECTED_PROFILE}"
    exit 1
fi

if [[ ! -f "config/odoo.conf.template" ]]; then
    echo -e "${RED}[ERROR] File config/odoo.conf.template tidak ditemukan!${NC}"
    exit 1
fi

CURRENT_ADMIN_PASS="${ADMIN_PASSWORD:-}"
CURRENT_WORKERS="${ODOO_WORKERS:-4}"
CURRENT_LIMIT_SOFT="${ODOO_LIMIT_MEMORY_SOFT:-2147483648}"
CURRENT_LIMIT_HARD="${ODOO_LIMIT_MEMORY_HARD:-2684354560}"
CURRENT_TIME_CPU="${ODOO_LIMIT_TIME_CPU:-600}"
CURRENT_TIME_REAL="${ODOO_LIMIT_TIME_REAL:-1200}"
CURRENT_LIST_DB="${LIST_DB:-True}"
CURRENT_DBFILTER="${ODOO_DBFILTER:-.*}"

sed -e "s|\${ADMIN_PASSWORD}|$(escape_sed_repl "$CURRENT_ADMIN_PASS")|g" \
    -e "s|\${ODOO_WORKERS}|$(escape_sed_repl "$CURRENT_WORKERS")|g" \
    -e "s|\${ODOO_LIMIT_MEMORY_SOFT}|$(escape_sed_repl "$CURRENT_LIMIT_SOFT")|g" \
    -e "s|\${ODOO_LIMIT_MEMORY_HARD}|$(escape_sed_repl "$CURRENT_LIMIT_HARD")|g" \
    -e "s|\${ODOO_LIMIT_TIME_CPU}|$(escape_sed_repl "$CURRENT_TIME_CPU")|g" \
    -e "s|\${ODOO_LIMIT_TIME_REAL}|$(escape_sed_repl "$CURRENT_TIME_REAL")|g" \
    -e "s|\${LIST_DB}|$(escape_sed_repl "$CURRENT_LIST_DB")|g" \
    -e "s|\${ODOO_DBFILTER}|$(escape_sed_repl "$CURRENT_DBFILTER")|g" \
    -e "s|\${ODOO_ADDONS_PATH}|$(escape_sed_repl "$ADDONS_PATH")|g" \
    config/odoo.conf.template > config/odoo.conf

if grep -qE '\$\{[A-Z0-9_]+\}' config/odoo.conf; then
    echo -e "${RED}[ERROR] Masih terdapat placeholder yang belum tersubstitusi di config/odoo.conf!${NC}"
    exit 1
fi

chmod 644 config/odoo.conf
echo -e "  ${GREEN}✓ config/odoo.conf berhasil digenerate (chmod 644, dapat dibaca user container odoo).${NC}"

# ------------------------------------------------------------------------------
# RANGKUMAN & PETUNJUK DEPLOY PRODUKSI
# ------------------------------------------------------------------------------
echo ""
echo -e "${GREEN}======================================================================${NC}"
echo -e "${BOLD}${GREEN}        INISIALISASI SELESAI & SISTEM SIAP DI-DEPLOY!                 ${NC}"
echo -e "${GREEN}======================================================================${NC}"
echo ""
echo -e "${BOLD}Informasi Konfigurasi Sistem:${NC}"
echo -e "  - Profil Terpilih   : ${CYAN}${PROFILE_LABEL}${NC}"
echo -e "  - Branch Modul      : ${CYAN}${MODULES_BRANCH:-20.0}${NC}"
echo -e "  - Addons Path       : ${PURPLE}${ADDONS_PATH}${NC}"
echo -e "  - Database Produksi : ${CYAN}${ODOO_DB_NAME:-npo_production}${NC}"
echo -e "  - Database Password : ${YELLOW}(Tersimpan aman di file .env)${NC}"
echo -e "  - Master Password   : ${YELLOW}${CURRENT_ADMIN_PASS}${NC}"
echo -e "  - Status list_db    : ${YELLOW}${CURRENT_LIST_DB}${NC} (Aktif sementara untuk bootstrap database awal)"
echo ""
echo -e "${BOLD}${YELLOW}LANGKAH BERIKUTNYA UNTUK MENJALANKAN:${NC}"
echo -e "1. Sesuaikan domain, email SSL, dan nama DB Odoo di ${CYAN}.env${NC}:"
echo -e "   ${BLUE}nano .env${NC}"
echo -e "   (Set ${CYAN}DOMAIN_NAME=erp.yayasananda.or.id${NC}, ${CYAN}ACME_EMAIL=admin@yayasananda.or.id${NC}, ${CYAN}ODOO_DB_NAME=${ODOO_DB_NAME:-npo_production}${NC})"
echo ""
echo -e "2. Build image Odoo (dengan pustaka Python NPO) dan jalankan seluruh layanan:"
echo -e "   ${GREEN}docker compose up -d --build${NC}"
echo ""
echo -e "3. Buat Database Pertama Kali (Bootstrap):"
echo -e "   - Buka browser: ${PURPLE}https://<domain-anda>/web/database/manager${NC}"
echo -e "   - Masukkan Master Password di atas dan buat database bernama ${CYAN}${ODOO_DB_NAME:-npo_production}${NC}."
echo ""
echo -e "4. ${RED}WAJIB PRODUKSI${NC} — Kunci Database Manager setelah database selesai dibuat:"
echo -e "   ${GREEN}./scripts/lock-production.sh${NC}"
echo -e "   (Mengubah ${CYAN}list_db = False${NC} di .env & config/odoo.conf lalu merestart Odoo)"
echo ""
echo -e "5. Pemantauan Log & Backup:"
echo -e "   - Cek log sistem: ${BLUE}docker compose logs -f${NC}"
echo -e "   - Backup data   : ${BLUE}./scripts/backup.sh${NC}"
echo -e "   - Restore data  : ${BLUE}./scripts/restore.sh backups/<nama_file_backup>.tar.gz${NC}"
echo ""
