#!/usr/bin/env bash
# =====================================================================================
# Uji TAMPILAN CBT v1.30.0 — NASKAH BANK SOAL RAPI pada lembar cetak (Playwright).
# Dijalankan pada SALINAN aplikasi di /tmp; data aplikasi TIDAK disentuh.
# Pemakaian: bash check_cbt_bank_soal_rapi_ui.sh
# =====================================================================================
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_bank_soal_rapi_ui
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8951 8979); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then PORT=$p; break; fi
    exec 3<&- 2>/dev/null || true
  done
fi
BASE="http://127.0.0.1:$PORT"

echo "== Menyiapkan salinan aplikasi di $KERJA =="
rm -rf "$KERJA"; mkdir -p "$KERJA"
cp -r "$DIR"/. "$KERJA"/
rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php"
# Fixture tidak mengisi pembahasan; satu soal diberi pembahasan agar baris "Pembahasan:" ikut diuji.
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$KERJA"'/inc/init.php";
q("UPDATE soal SET pembahasan = ? WHERE id = (SELECT MIN(id) FROM soal WHERE sekolah_id = 1)",
  ["Teks naratif memakai Simple Past Tense; bentuk lampau yang tepat adalah ran."]);'

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_bank_soal_rapi_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

gagal=0
BASE_URL="$BASE" PDF=/tmp/cbt_bank_soal_rapi_ui.pdf node "$DIR/check_cbt_bank_soal_rapi_ui.js" || gagal=1

echo
echo "== Ringkasan =="
if [ "$gagal" -eq 0 ]; then echo "  SEMUA PEMERIKSAAN TAMPILAN LULUS"; else echo "  ADA PEMERIKSAAN TAMPILAN YANG GAGAL"; fi
exit "$gagal"
