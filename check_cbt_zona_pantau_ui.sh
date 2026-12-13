#!/usr/bin/env bash
# Uji tampilan ZONA WAKTU (WIB/WITA/WIT) + "LIHAT UJIAN" — CBT v1.33.0 (Playwright).
# Memakai SALINAN aplikasi di /tmp (data aplikasi live tidak disentuh).
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_zona_ui
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8780 8795); do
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

# Bahan uji: ujian TANPA jadwal (zona komputer harus terdeteksi otomatis) + tiga sesi peserta
# dengan pelanggaran berbeda (0/2/3) supaya kolom Pelanggaran dapat diperiksa.
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$KERJA"'/inc/init.php";
$now = date("Y-m-d H:i:s");
$sid = 1;
$kelas = (int) val("SELECT id FROM kelas WHERE sekolah_id = ? AND nama = ?", [$sid, "VII-A"], 0);
$tambah = function (string $nis, string $nama, int $kelas) use ($sid, $now): int {
    $ada = one("SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?", [$sid, $nis]);
    if ($ada) { return (int) $ada["id"]; }
    q("INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, aktif, status, dibuat)
       VALUES (?,?,?,?,?,?,1,\"aktif\",?)", [$sid, $nis, "00" . $nis, $nama, "L", $kelas, $now]);
    return (int) db()->lastInsertId();
};
$swA = (int) val("SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?", [$sid, "S-001"], 0);
$swC = $tambah("S-003", "Cahya Sedang Ujian", $kelas);
$swD = $tambah("S-004", "Dewi Sudah Selesai", $kelas);
$uj = (int) val("SELECT id FROM ujian WHERE sekolah_id = ? ORDER BY id LIMIT 1", [$sid], 0);
// TANPA jadwal -> popup Atur harus memilih zona komputer otomatis.
q("UPDATE ujian SET mulai = NULL, selesai = NULL, zona = ?, status = ? WHERE id = ?", ["WIB", "aktif", $uj]);
$sesi = function (int $sw, string $status, ?string $selesai, int $langgar) use ($sid, $uj, $now): void {
    q("DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?", [$uj, $sw]);
    q("INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, pelanggaran, nilai)
       VALUES (?,?,?,?,?,?,?,?)",
        [$sid, $uj, $sw, $now, $selesai, $status, $langgar, $status === "dikumpulkan" ? 80 : null]);
};
$sesi($swA, "mengerjakan", null, 0);
$sesi($swC, "mengerjakan", null, 2);
$sesi($swD, "dikumpulkan", $now, 3);
echo $uj;' > "$KERJA/.ujian_id"
UJ=$(cat "$KERJA/.ujian_id")
echo "== Ujian uji: id=$UJ =="

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_zona_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

BASE_URL="$BASE" CBT_UJIAN="$UJ" CBT_DB="$KERJA/data/cbt.sqlite" node "$DIR/check_cbt_zona_pantau_ui.js" || gagal=1

echo "== Log server =="
if grep -qiE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_zona_ui.log; then
  grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_zona_ui.log | head -5
  exit 1
fi
echo "  ok   tanpa galat PHP pada log server"
exit "${gagal:-0}"
