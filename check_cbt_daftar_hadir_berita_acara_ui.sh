#!/usr/bin/env bash
# Uji tampilan Lembar Cetak Administrasi Ujian (Daftar Hadir & Berita Acara) — Playwright,
# memakai SALINAN aplikasi di /tmp (data aplikasi tidak disentuh).
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_dh_ui
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8951 8960); do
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

# Bahan uji: jadwal tetap, satu peserta sudah mengerjakan, beberapa siswa tambahan pada kelas
# sasaran supaya lembar daftar hadir berisi lebih dari dua baris.
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$KERJA"'/inc/init.php";
$now = date("Y-m-d H:i:s");
$ujianId = (int) val("SELECT id FROM ujian WHERE sekolah_id = 1 ORDER BY id LIMIT 1", [], 0);
q("UPDATE ujian SET mulai = ?, selesai = ?, jenis_ujian = ? WHERE id = ?",
  ["2026-03-14 09:00:00", "2026-03-14 10:00:00", "Penilaian Akhir Semester", $ujianId]);
for ($i = 1; $i <= 2; $i++) {
    $nis = "UI-DH-00" . $i;
    if (!val("SELECT id FROM siswa WHERE sekolah_id = 1 AND nis = ?", [$nis])) {
        q("INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, aktif, status, dibuat)
           VALUES (1,?,?,?,?,1,1,\"aktif\",?)",
          [$nis, "00$nis", "Peserta Daftar Hadir " . $i, ($i % 2 ? "L" : "P"), $now]);
    }
}
$sw1 = (int) val("SELECT id FROM siswa WHERE sekolah_id = 1 AND nis = ?", ["S-001"], 0);
if (!val("SELECT id FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?", [$ujianId, $sw1])) {
    q("INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai)
       VALUES (1,?,?,?,?,?,?)", [$ujianId, $sw1, $now, $now, "dikumpulkan", 90]);
}
echo $ujianId;' > "$KERJA/.ujian_id"
UJ=$(cat "$KERJA/.ujian_id")
rm -f "$KERJA/.ujian_id"
echo "== Ujian uji: id=$UJ =="

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_dh_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

gagal=0
BASE_URL="$BASE" CBT_UJIAN="$UJ" node "$DIR/check_cbt_daftar_hadir_berita_acara_ui.js" || gagal=1
grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_dh_ui.log | head -5 || true
exit "$gagal"
