#!/usr/bin/env bash
# ==============================================================================
# NPO ODOO DOCKER - MODULE DOWNLOAD & UPDATE UTILITY
# Inisiatif Turnkey ERP Lembaga Nirlaba Indonesia (Wakaf, Zakat & Lembaga Sosial)
# Standar: BWI (PSAK 412), BAZNAS (PSAK 109), Kemensos (ISAK 35)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
EXTRA_ADDONS_DIR="$PROJECT_ROOT/extra-addons"

cd "$PROJECT_ROOT"

# Muat variabel lingkungan dari .env jika ada
if [[ -f "$PROJECT_ROOT/.env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$PROJECT_ROOT/.env"
    set +a
fi

BRANCH="${MODULES_BRANCH:-20.0}"
PROFILE="${NPO_PROFILE:-1}"

echo "===================================================================="
echo "      UNDUH / PERBARUI EKOSISTEM MODUL NIRLABA INDONESIA           "
echo "===================================================================="
echo "Direktori Target: $EXTRA_ADDONS_DIR"
echo "Profil Aktif    : Profil $PROFILE"
echo "Branch Git      : $BRANCH"
echo "===================================================================="

mkdir -p "$EXTRA_ADDONS_DIR"

# Bersihkan symlink warisan di tingkat atas ./extra-addons (jika ada)
find "$EXTRA_ADDONS_DIR" -maxdepth 1 -type l -delete 2>/dev/null || true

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

sync_one_repo() {
    local REPO_NAME="$1"
    local REPO_URL
    REPO_URL=$(get_repo_url "$REPO_NAME")
    local TARGET_DIR="$EXTRA_ADDONS_DIR/${REPO_NAME}"
    local LOCAL_SOURCE="$PROJECT_ROOT/${REPO_NAME}"
    local -a CANDIDATE_BRANCHES=("$BRANCH")
    local b

    for b in "19.0" "main"; do
        if [[ "$b" != "$BRANCH" ]]; then
            CANDIDATE_BRANCHES+=("$b")
        fi
    done

    echo ""
    echo "→ Memproses repositori: ${REPO_NAME}"

    if [[ -d "$LOCAL_SOURCE" ]]; then
        echo "  Menggunakan sumber lokal dari $LOCAL_SOURCE..."
        rm -rf "$TARGET_DIR"
        cp -r "$LOCAL_SOURCE" "$TARGET_DIR"
        return 0
    fi

    if [[ -d "$TARGET_DIR/.git" ]]; then
        if [[ -n "$(git -C "$TARGET_DIR" status --porcelain 2>/dev/null)" ]]; then
            echo "  [WARN] Working tree $TARGET_DIR memiliki perubahan lokal; lewati update otomatis."
            return 0
        fi

        echo "  Memperbarui modul via shallow fetch..."
        local updated=false
        for b in "${CANDIDATE_BRANCHES[@]}"; do
            if git -C "$TARGET_DIR" fetch --depth 1 origin "$b" 2>/dev/null; then
                git -C "$TARGET_DIR" checkout -B "$b" FETCH_HEAD >/dev/null 2>&1
                echo "  ✓ Modul ${REPO_NAME} diperbarui ke branch ${b}."
                updated=true
                break
            fi
        done
        if [[ "$updated" != "true" ]]; then
            echo "  [WARN] Gagal memperbarui ${REPO_NAME} dari remote; mempertahankan versi lokal."
        fi
        return 0
    fi

    echo "  Mengkloning dari ${REPO_URL} (branch: ${BRANCH})..."
    local cloned=false
    for b in "${CANDIDATE_BRANCHES[@]}"; do
        if git clone --branch "$b" --depth 1 "$REPO_URL" "$TARGET_DIR" 2>/dev/null; then
            echo "  ✓ Kloning modul ${REPO_NAME} (branch ${b}) berhasil."
            cloned=true
            break
        fi
    done

    if [[ "$cloned" != "true" ]]; then
        echo "  [WARN] Kloning remote tidak dapat diselesaikan. Menyiapkan direktori lokal..."
        mkdir -p "$TARGET_DIR"
    fi
}

case "$PROFILE" in
    1)
        sync_one_repo "npo-core-modules"
        sync_one_repo "waqf-odoo-modules"
        ;;
    2)
        sync_one_repo "npo-core-modules"
        sync_one_repo "zakat-odoo-modules"
        ;;
    3)
        sync_one_repo "npo-core-modules"
        sync_one_repo "lks-odoo-modules"
        ;;
    4)
        sync_one_repo "npo-core-modules"
        sync_one_repo "waqf-odoo-modules"
        sync_one_repo "zakat-odoo-modules"
        sync_one_repo "lks-odoo-modules"
        ;;
    *)
        echo "[ERROR] NPO_PROFILE tidak valid: '$PROFILE' (harus 1, 2, 3, atau 4)." >&2
        exit 1
        ;;
esac

# Set permission yang aman tanpa menandai file .py/.xml sebagai executable
chmod -R a+rX "$EXTRA_ADDONS_DIR"

echo ""
echo "===================================================================="
echo "Daftar Modul Odoo yang Terdeteksi di $EXTRA_ADDONS_DIR:"
find "$EXTRA_ADDONS_DIR" -maxdepth 2 -name "__manifest__.py" | sort | sed "s|$EXTRA_ADDONS_DIR/|  - |; s|/__manifest__.py||" || true
echo "===================================================================="
echo "Untuk mengaktifkan modul di antarmuka Odoo:"
echo "1. Buka Odoo dengan hak Administrator."
echo "2. Aktifkan Developer Mode (Pengaturan -> Aktifkan mode pengembang)."
echo "3. Buka menu Apps -> Klik 'Update Apps List'."
echo "4. Cari modul sesuai sektor (Wakaf / Zakat / LKS / NPO) lalu klik Install."
echo "===================================================================="
