#!/usr/bin/env bash
# =====================================================================================
# Uji TAMPILAN ALAMAT RAPI aplikasi CBT (v1.37.0) — Playwright.
#
# Permintaan pemilik: *"Apakah bisa semua alamat .php di sembunyikan agar terlihat profesional?
# seperti aplikasi supervisi atau e-guru yang tidak muncul"*
#
# Memeriksa (melalui peramban sungguhan): setelah masuk, SETIAP halaman yang dibuka lewat menu
# sidebar beralamat rapi (tanpa `.php`), gaya & skrip tetap termuat (tautan relatif benar),
# alamat `.php` lama tetap bekerja, alamat bergaris miring di ujung dialihkan ke bentuk rapi,
# tombol/formulir mengarah ke alamat rapi, dan tidak ada galat konsol.
#
# Pemakaian:  bash check_cbt_rute_ui.sh
# Basis data uji = SALINAN di /tmp (basis data aplikasi TIDAK pernah disentuh).
# =====================================================================================
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
JS="$DIR/check_cbt_rute_ui.js"

PORT=""
for _p in $(seq 8850 8899); do
  if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
  exec 3<&- 2>/dev/null || true
done
[ -n "$PORT" ] || { echo "Tidak ada port uji yang bebas"; exit 1; }

KERJA="/tmp/cbt_rute_ui_$$"
PUB="$KERJA/pub"
mkdir -p "$PUB"
cp -r "$DIR" "$PUB/cbt"
chmod -R 777 "$PUB/cbt/data"
rm -f "$PUB/cbt/data/"*.sqlite "$PUB/cbt/data/"*.sqlite-wal "$PUB/cbt/data/"*.sqlite-shm \
      "$PUB/cbt/data/.schema_ok"
rm -rf "$PUB/cbt/data/sessions"
mkdir -p "$PUB/cbt/data/sessions"; chmod 777 "$PUB/cbt/data" "$PUB/cbt/data/sessions" 2>/dev/null || true
CBT_DB_FILE="$PUB/cbt/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite \
  "$PUB/cbt/fixture_cbt.php" >/dev/null 2>&1

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$PUB" "$DIR/../cbt_router.php" \
  > "/tmp/cbt_rute_ui_srv_$$.log" 2>&1 &
SRV_PID=$!
bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA"; }
trap bersihkan EXIT

BASE="http://127.0.0.1:$PORT/cbt"
for _i in $(seq 1 30); do
  curl -s -o /dev/null "$BASE/login" && break
  sleep 0.4
done

printf '\n\033[1mUji tampilan: ALAMAT RAPI CBT (Playwright)\033[0m\n'
BASE_URL="$BASE" SHOT_DIR="/tmp/cbt_rute_shot_$$" node "$JS"
HASIL=$?
exit $HASIL
