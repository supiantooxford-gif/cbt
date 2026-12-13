#!/usr/bin/env bash
# =====================================================================================
# Uji tampilan PENANDA "SUDAH DIJAWAB" pada layar pengerjaan siswa (Playwright).
#
# Latar belakang (bug nyata yang dilaporkan pemilik): siswa sudah menjawab soal BENAR/SALAH
# dan MENJODOHKAN, tetapi nomor soalnya tidak berubah hijau dan dianggap belum dikerjakan.
#
# Skrip ini membuat SALINAN aplikasi + basis data uji di /tmp (data aplikasi tidak disentuh),
# lalu memeriksa tanda hijau, penghitung "Terjawab", tersimpannya jawaban di server, dan
# nilainya saat dikumpulkan.
#
# Cara pakai:  bash check_cbt_soal_terjawab_ui.sh
# =====================================================================================
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_terjawab_ui
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8951 8999); do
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
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_terjawab_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do
  curl -s -o /dev/null "$BASE/login.php" && break
  sleep 0.4
done

LOG=/tmp/cbt_terjawab_ui_out.txt
gagal=0
BASE_URL="$BASE" node "$DIR/check_cbt_soal_terjawab_ui.js" > "$LOG" 2>&1 || gagal=1
cat "$LOG" || true

echo
echo "== Ringkasan =="
if [ "$gagal" -eq 0 ]; then
  echo "  SEMUA PEMERIKSAAN TAMPILAN LULUS"
else
  echo "  ADA PEMERIKSAAN YANG GAGAL"
fi
grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_terjawab_ui.log | head -5 || true
exit "$gagal"
