#!/usr/bin/env bash
# Uji tampilan KOLOM "SKOR URAIAN" — CBT v1.34.0 (Playwright).
# Memakai SALINAN aplikasi di /tmp (data aplikasi live tidak disentuh).
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_uraian_ui
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8830 8845); do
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

# Bahan uji: ujian A berisi 2 PG (5) + 2 uraian (10 & 20), tiga peserta dengan skor uraian
# 23 / 6,5 / 0; dan ujian B TANPA soal uraian (kolom harus "-").
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$KERJA"'/inc/init.php";
$now = date("Y-m-d H:i:s"); $sid = 1;
$uj = (int) val("SELECT id FROM ujian WHERE sekolah_id = ? ORDER BY id LIMIT 1", [$sid], 0);
$guru = (int) val("SELECT guru_id FROM ujian WHERE id = ?", [$uj], 0);
q("UPDATE ujian SET judul = ?, kktp = 75, status = \"aktif\" WHERE id = ?", ["Ujian Beruraian", $uj]);
q("DELETE FROM soal WHERE ujian_id = ?", [$uj]);
$pg = [];
foreach ([1, 2] as $i) {
    q("INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?,?)", [$sid, $uj, "pg", "PG " . $i, opsi_encode(["A","B","C","D"]), "0", 5, null, $i, $now]);
    $pg[] = (int) db()->lastInsertId();
}
q("INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
   VALUES (?,?,?,?,?,?,?,?,?,?)", [$sid, $uj, "uraian", "Uraikan A.", null, "klorofil", 10, null, 3, $now]);
$ur1 = (int) db()->lastInsertId();
q("INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
   VALUES (?,?,?,?,?,?,?,?,?,?)", [$sid, $uj, "uraian", "Uraikan B.", null, "lambung", 20, null, 4, $now]);
$ur2 = (int) db()->lastInsertId();
$siswa = all("SELECT id, nis FROM siswa WHERE sekolah_id = ? ORDER BY id", [$sid]);
$ada3 = one("SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?", [$sid, "UR-003"]);
if (!$ada3) {
    q("INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, aktif, status, dibuat)
       VALUES (?,?,?,?,?,?,1,\"aktif\",?)",
        [$sid, "UR-003", "00UR-003", "Citra Tanpa Uraian", "P",
         (int) val("SELECT id FROM kelas WHERE sekolah_id = ? ORDER BY urutan LIMIT 1", [$sid], 0), $now]);
    $ada3 = one("SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?", [$sid, "UR-003"]);
}
$tiga = [(int) $siswa[0]["id"], (int) $siswa[1]["id"], (int) $ada3["id"]];
$skorU = [[8.0, 15.0], [6.5, null], [null, null]];
foreach ($tiga as $i => $sw) {
    q("DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?", [$uj, $sw]);
    q("INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai)
       VALUES (?,?,?,?,?,?,0)", [$sid, $uj, $sw, $now, $now, "dikumpulkan"]);
    $sesi = (int) db()->lastInsertId();
    foreach ($pg as $so) {
        q("INSERT INTO jawaban (sesi_id, soal_id, jawaban, benar, skor, dijawab, manual) VALUES (?,?,?,?,?,?,0)",
            [$sesi, $so, "0", 1, 5, $now]);
    }
    foreach ([[$ur1, $skorU[$i][0]], [$ur2, $skorU[$i][1]]] as $d) {
        if ($d[1] === null) { continue; }
        q("INSERT INTO jawaban (sesi_id, soal_id, jawaban, benar, skor, dijawab, manual) VALUES (?,?,?,?,?,?,1)",
            [$sesi, $d[0], "Jawaban uraian.", 1, (float) $d[1], $now]);
    }
    sesi_hitung($sesi);
}
// Ujian B tanpa soal uraian (milik guru yang sama supaya halaman boleh dibuka).
q("INSERT INTO ujian (sekolah_id, guru_id, judul, jenis_ujian, durasi, status, kktp, dibuat, diubah)
   VALUES (?,?,?,?,?,?,?,?,?)",
    [$sid, $guru, "Ujian Tanpa Uraian", "Ulangan Harian", 60, "aktif", 75, $now, $now]);
$uj2 = (int) db()->lastInsertId();
foreach ([1, 2] as $i) {
    q("INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?,?)", [$sid, $uj2, "pg", "PG B" . $i, opsi_encode(["A","B"]), "0", 10, null, $i, $now]);
}
q("INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai)
   VALUES (?,?,?,?,?,?,0)", [$sid, $uj2, $tiga[0], $now, $now, "dikumpulkan"]);
$s2 = (int) db()->lastInsertId();
foreach (all("SELECT id FROM soal WHERE ujian_id = ?", [$uj2]) as $so) {
    q("INSERT INTO jawaban (sesi_id, soal_id, jawaban, benar, skor, dijawab, manual) VALUES (?,?,?,?,?,?,0)",
        [$s2, (int) $so["id"], "0", 1, 10, $now]);
}
sesi_hitung($s2);
echo $uj . " " . $uj2 . PHP_EOL;' > "$KERJA/.ujian_id"
read -r UJ UJ2 < "$KERJA/.ujian_id" || true
echo "== Ujian uji: beruraian=$UJ tanpa_uraian=$UJ2 =="

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_uraian_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

BASE_URL="$BASE" CBT_UJIAN="$UJ" CBT_UJIAN2="$UJ2" node "$DIR/check_cbt_skor_uraian_ui.js" || gagal=1

echo "== Log server =="
if grep -qiE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_uraian_ui.log; then
  grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_uraian_ui.log | head -5
  exit 1
fi
echo "  ok   tanpa galat PHP pada log server"
exit "${gagal:-0}"
