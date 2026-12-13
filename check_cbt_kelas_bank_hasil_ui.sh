#!/usr/bin/env bash
# =====================================================================================
# Uji TAMPILAN CBT v1.31.0 — kolom Kelas pada Rekap Hasil Ujian + saringan Kelas pada Bank
# Soal (dijalankan pada SALINAN di /tmp; data aplikasi TIDAK disentuh).
# Pemakaian: bash check_cbt_kelas_bank_hasil_ui.sh
# =====================================================================================
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_kelas_bh_ui
PORT="${CBT_UI_PORT:-}"
PHPX="php -d extension=pdo -d extension=pdo_sqlite"
if [ -z "$PORT" ]; then
  for p in $(seq 8952 8979); do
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
CBT_DB_FILE="$KERJA/data/cbt.sqlite" $PHPX "$KERJA/fixture_cbt.php" >/dev/null

# Keadaan uji: ujian kelas VII-B saja, ujian tanpa kelas, ujian milik guru lain (VII-A), dan
# kelas VII-C yang belum punya ujian.
CBT_DB_FILE="$KERJA/data/cbt.sqlite" $PHPX -r '
require "'"$KERJA"'/inc/init.php";
$sid = (int) val("SELECT id FROM sekolah ORDER BY id LIMIT 1");
$ahmad = (int) val("SELECT id FROM guru WHERE nip = ? AND sekolah_id = ?", ["G-001", $sid]);
$siti  = (int) val("SELECT id FROM guru WHERE nip = ? AND sekolah_id = ?", ["G-002", $sid]);
$mapel = (int) val("SELECT id FROM mapel WHERE sekolah_id = ? ORDER BY urutan LIMIT 1", [$sid], 0);
$ka = (int) val("SELECT id FROM kelas WHERE nama = ? AND sekolah_id = ?", ["VII-A", $sid]);
$kb = (int) val("SELECT id FROM kelas WHERE nama = ? AND sekolah_id = ?", ["VII-B", $sid]);
$now = date("Y-m-d H:i:s");
$buat = function (string $judul, int $guru, array $kelas, string $soal) use ($sid, $mapel, $now): int {
    q("INSERT INTO ujian (sekolah_id, mapel_id, guru_id, judul, keterangan, jenis_ujian, durasi, status, dibuat, diubah)
       VALUES (?,?,?,?,?,?,?,?,?,?)", [$sid, $mapel, $guru, $judul, "-", "Ulangan Harian", 45, "aktif", $now, $now]);
    $uj = (int) db()->lastInsertId();
    foreach ($kelas as $k) { q("INSERT OR IGNORE INTO ujian_kelas (ujian_id, kelas_id) VALUES (?,?)", [$uj, $k]); }
    q("INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, urutan, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?)", [$sid, $uj, "pg", $soal, opsi_encode(["A", "B"]), json_encode(0), 1, 10, $now]);
    return $uj;
};
$buat("Asesmen Khusus Kelas B", $ahmad, [$kb], "Soal khusus kelas B");
$buat("Asesmen Tanpa Kelas", $ahmad, [], "Soal tanpa kelas sasaran");
$buat("Asesmen Milik Siti", $siti, [$ka], "Soal milik Siti Aminah");
q("INSERT INTO kelas (sekolah_id, nama, tingkat, urutan, dibuat) VALUES (?,?,?,?,?)", [$sid, "VII-C", "7", 30, $now]);
echo "keadaan uji siap\n";'

$PHPX -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_kelas_bh_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

gagal=0
BASE_URL="$BASE" node "$DIR/check_cbt_kelas_bank_hasil_ui.js" || gagal=1

echo
echo "== Ringkasan =="
if [ "$gagal" -eq 0 ]; then echo "  SEMUA PEMERIKSAAN TAMPILAN LULUS"; else echo "  ADA PEMERIKSAAN YANG GAGAL"; fi
grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_kelas_bh_ui.log | head -5 || true
exit "$gagal"
