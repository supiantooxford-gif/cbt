#!/usr/bin/env bash
# =====================================================================================
# Uji TAMPILAN halaman Log Aktivitas (Super Admin) aplikasi CBT — Playwright.
#
# Permintaan pemilik: *"Pada akun super admin tambahkan menu log aktifitas yang isinya sama
# seperti pada log aktifitas di aplikasi e-PKKM."*
#
# Memeriksa: menu & halaman, daftar pengguna online, tabel riwayat, saringan, paginasi 10 baris,
# hapus satu baris, "Bersihkan Riwayat Lama" (konfirmasi & SELURUH riwayat), serta kerapian
# pada 1440px dan 390px tanpa galat konsol.
#
# Pemakaian:  bash check_cbt_log_ui.sh
# Basis data uji = SALINAN di /tmp (basis data aplikasi TIDAK pernah disentuh).
# =====================================================================================
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
DIR="${CBT_DIR:-$DIR}"
JS="$(cd "$(dirname "$0")" && pwd)/check_cbt_log_ui.js"

PORT=""
for _p in $(seq 8800 8849); do
  if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
  exec 3<&- 2>/dev/null || true
done
[ -n "$PORT" ] || { echo "Tidak ada port uji yang bebas"; exit 1; }
BASE="http://127.0.0.1:$PORT"
KERJA="/tmp/cbt_log_ui_$$"
rm -rf "$KERJA"; mkdir -p "$KERJA"
cp -r "$DIR"/. "$KERJA"/
rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_log_ui_srv_$$.log" 2>&1 &
SRV_PID=$!
bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA"; }
trap bersihkan EXIT
for _i in $(seq 1 25); do
  curl -s -o /dev/null "$BASE/login.php" && break
  sleep 0.4
done

DB="$KERJA/data/cbt.sqlite"
# Riwayat contoh: 15 baris (sepertiga GAGAL) + satu baris KELUAR. Waktu memakai jam lokal
# aplikasi (Asia/Jakarta = UTC+7) supaya tampil masuk akal.
sqlite3 "$DB" <<'SQL'
DELETE FROM log_aktivitas;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 15)
INSERT INTO log_aktivitas (nama, username, role, sekolah, aktivitas, keterangan, ip, peramban, waktu)
SELECT 'Guru Uji ' || i, 'guru' || i, 'guru', 'MA Uji CBT',
       CASE WHEN i % 3 = 0 THEN 'gagal' ELSE 'masuk' END,
       CASE WHEN i % 3 = 0 THEN 'Nama pengguna atau kata sandi salah' ELSE NULL END,
       '10.20.30.' || i, 'Chrome 120 · Windows · Komputer',
       strftime('%Y-%m-%d %H:%M:%S', 'now', '+7 hours', '-' || (i * 2) || ' minutes')
FROM n;
INSERT INTO log_aktivitas (nama, username, role, sekolah, aktivitas, ip, peramban, waktu)
VALUES ('Kepala Uji', 'kepala_uji', 'operator', 'MA Uji CBT', 'keluar', '10.20.30.99',
        'Firefox 121 · Android · HP', strftime('%Y-%m-%d %H:%M:%S', 'now', '+7 hours', '-60 minutes'));
SQL

printf '\n\033[1mUji tampilan: Log Aktivitas CBT (Playwright)\033[0m\n'
BASE_URL="$BASE" SHOT_DIR="/tmp/cbt_log_shot_$$" node "$JS"
HASIL=$?
exit $HASIL
