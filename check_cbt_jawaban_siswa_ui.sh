#!/usr/bin/env bash
# Uji tampilan LIHAT JAWABAN SISWA — CBT v1.35.0 (Playwright).
# Memakai SALINAN aplikasi di /tmp (data aplikasi live tidak disentuh).
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_jawab_ui
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8860 8875); do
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

# Bahan uji: siswa A menjawab semua jenis soal (uraian dikoreksi guru), siswa B hanya 2 butir.
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$KERJA"'/inc/init.php";
$now = date("Y-m-d H:i:s"); $sid = 1;
$uj = (int) val("SELECT id FROM ujian WHERE sekolah_id = ? ORDER BY id LIMIT 1", [$sid], 0);
$soal = all("SELECT * FROM soal WHERE ujian_id = ? ORDER BY urutan, id", [$uj]);
$per = [];
foreach ($soal as $s) { $per[(string) $s["jenis"]] = (int) $s["id"]; }
$buat = function (int $sw, array $jawab, ?array $manual) use ($uj, $now): int {
    q("DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?", [$uj, $sw]);
    q("INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai, pelanggaran)
       VALUES (1,?,?,?,?,?,0,2)", [$uj, $sw, $now, $now, "dikumpulkan"]);
    $id = (int) db()->lastInsertId();
    foreach ($jawab as $sid2 => $j) { jawaban_simpan($id, (int) $sid2, $j); }
    if ($manual !== null) {
        foreach ($manual as $sid2 => $skor) {
            q("UPDATE jawaban SET skor = ?, manual = 1 WHERE sesi_id = ? AND soal_id = ?", [(float) $skor, $id, (int) $sid2]);
        }
    }
    sesi_hitung($id);
    return $id;
};
$swA = (int) val("SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?", [$sid, "S-001"], 0);
$swB = (int) val("SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?", [$sid, "S-002"], 0);
$A = $buat($swA, [
    $per["pg"] => 0, $per["pgk"] => [0, 1], $per["bs"] => ["B", "S"],
    $per["jodoh"] => ["0", "1", "2"], $per["isian"] => "jawaban salah",
    $per["uraian"] => "Tumbuhan memakai klorofil dan cahaya matahari.",
], [$per["uraian"] => 3.0]);
$B = $buat($swB, [$per["pg"] => 1, $per["pgk"] => [0]], null);
echo $uj . " " . $A . " " . $B . PHP_EOL;' > "$KERJA/.uji"
read -r UJ SESI_A SESI_B < "$KERJA/.uji" || true
echo "== Ujian=$UJ sesiA=$SESI_A sesiB=$SESI_B =="

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_jawab_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

BASE_URL="$BASE" CBT_UJIAN="$UJ" CBT_SESI_A="$SESI_A" CBT_SESI_B="$SESI_B" \
  node "$DIR/check_cbt_jawaban_siswa_ui.js" || gagal=1

echo "== Log server =="
if grep -qiE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_jawab_ui.log; then
  grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_jawab_ui.log | head -5
  exit 1
fi
echo "  ok   tanpa galat PHP pada log server"
exit "${gagal:-0}"
