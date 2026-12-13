#!/usr/bin/env bash
# =====================================================================================
# Uji TAMPILAN penyaringan aktivasi pada halaman "Tarik Data dari e-GURU" (Playwright).
# Skrip ini membuat SALINAN aplikasi + basis data CBT + basis data e-GURU kecil di /tmp —
# data aplikasi (dan data e-GURU yang sebenarnya) TIDAK disentuh.
#
# Cara pakai:  bash check_cbt_aktivasi_tarik_ui.sh
# =====================================================================================
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_aktif_ui
EGDIR=/tmp/cbt_aktif_ui_eguru
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 9161 9210); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then PORT=$p; break; fi
    exec 3<&- 2>/dev/null || true
  done
fi
BASE="http://127.0.0.1:$PORT"

echo "== Menyiapkan salinan aplikasi di $KERJA =="
rm -rf "$KERJA" "$EGDIR"
mkdir -p "$KERJA" "$EGDIR"
cp -r "$DIR"/. "$KERJA"/
rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
mkdir -p "$KERJA/data/sessions"
chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true

EGDB="$EGDIR/eguru_uji.sqlite"
EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_eguru_uji.php" >/dev/null
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

# Status aktivasi seperti e-GURU sekarang + dua lembaga tambahan yang AKTIF supaya daftar
# tidak terlalu pendek saat diperiksa di layar.
EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite <<'PHP'
<?php
$p = new PDO('sqlite:' . getenv('EGURU_DB_FILE'), null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$p->exec("ALTER TABLE sekolah ADD COLUMN aktivasi TEXT");
$p->exec("ALTER TABLE sekolah ADD COLUMN aktif_sampai TEXT");
$p->exec("UPDATE sekolah SET aktivasi='aktif',    aktif_sampai=date('now','+300 day') WHERE id=1");
$p->exec("UPDATE sekolah SET aktivasi='uji_coba', aktif_sampai=NULL                  WHERE id=2");
$p->exec("UPDATE sekolah SET aktivasi='permanen', aktif_sampai=NULL                  WHERE id=3");
$p->exec("UPDATE sekolah SET aktivasi='aktif',    aktif_sampai=date('now','-10 day')  WHERE id=4");
$p->exec("INSERT INTO sekolah (id, nama, jenis, aktif, verifikasi, aktivasi, aktif_sampai) VALUES
  (91, 'MA Al-Islam Telaga Biru', 'madrasah', 1, 'disetujui', 'aktif', date('now','+120 day')),
  (92, 'MA. Bahrul Ulum', 'madrasah', 1, 'disetujui', 'permanen', NULL),
  (93, 'MTs Muhammadiyah Uji', 'madrasah', 1, 'disetujui', 'uji_coba', NULL),
  (94, 'MA Masa Aktif Habis', 'madrasah', 1, 'disetujui', 'aktif', date('now','-3 day'))");
PHP

EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_aktif_ui_srv.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do
  curl -s -o /dev/null "$BASE/login.php" && break
  sleep 0.4
done

gagal=0
LOG=/tmp/cbt_aktif_ui_out.txt
BASE_URL="$BASE" node "$DIR/check_cbt_aktivasi_tarik_ui.js" > "$LOG" 2>&1 || gagal=1
cat "$LOG" || true
exit "$gagal"
