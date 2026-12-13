#!/usr/bin/env bash
# =====================================================================================
# Uji TAMPILAN CBT v1.24.0 — pemisahan data milik guru (dijalankan pada SALINAN di /tmp).
# Data aplikasi TIDAK disentuh.
# Pemakaian: bash check_cbt_bank_guru_ui.sh
# =====================================================================================
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_bank_guru_ui
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8921 8949); do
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

# Keadaan uji: ujian milik AHMAD (fixture) diberi satu sesi selesai + perlu koreksi, lalu SITI
# dibuatkan ujian + soal sendiri supaya pembatasan dua arah benar-benar terbukti (bukan sekadar
# "kedua guru tidak punya data").
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$KERJA"'/inc/init.php";
$sid = (int) val("SELECT id FROM sekolah ORDER BY id LIMIT 1");
$ahmad = (int) val("SELECT id FROM guru WHERE nip = ? AND sekolah_id = ?", ["G-001", $sid]);
$siti  = (int) val("SELECT id FROM guru WHERE nip = ? AND sekolah_id = ?", ["G-002", $sid]);
$ujA   = (int) val("SELECT id FROM ujian WHERE guru_id = ? ORDER BY id LIMIT 1", [$ahmad]);
$siswa = (int) val("SELECT id FROM siswa WHERE nis = ? AND sekolah_id = ?", ["S-001", $sid]);
$mapel = (int) val("SELECT id FROM mapel WHERE sekolah_id = ? ORDER BY urutan LIMIT 1", [$sid]);
$kelas = (int) val("SELECT id FROM kelas WHERE sekolah_id = ? ORDER BY urutan LIMIT 1", [$sid]);
$now = date("Y-m-d H:i:s");
q("INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, status, nilai, perlu_koreksi) VALUES (?,?,?,?,?,?)",
  [$sid, $ujA, $siswa, "selesai", 80, 1]);
q("INSERT INTO ujian (sekolah_id, mapel_id, guru_id, judul, keterangan, jenis_ujian, durasi, status, dibuat, diubah)
   VALUES (?,?,?,?,?,?,?,?,?,?)",
  [$sid, $mapel, $siti, "Asesmen Bahasa Inggris", "-", "Ulangan Harian", 45, "draft", $now, $now]);
$ujS = (int) db()->lastInsertId();
q("INSERT OR IGNORE INTO ujian_kelas (ujian_id, kelas_id) VALUES (?,?)", [$ujS, $kelas]);
q("INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, urutan, dibuat)
   VALUES (?,?,?,?,?,?,?,?,?)",
  [$sid, $ujS, "pg", "Soal milik Siti Aminah", opsi_encode(["A", "B"]), json_encode(0), 1, 10, $now]);
echo "keadaan uji siap: ujian ahmad=$ujA, ujian siti=$ujS\n";'

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_bank_guru_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

gagal=0
BASE_URL="$BASE" node "$DIR/check_cbt_bank_guru_ui.js" || gagal=1

echo
echo "== Ringkasan =="
if [ "$gagal" -eq 0 ]; then echo "  SEMUA PEMERIKSAAN TAMPILAN LULUS"; else echo "  ADA PEMERIKSAAN YANG GAGAL"; fi
grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_bank_guru_ui.log | head -5 || true
exit "$gagal"
