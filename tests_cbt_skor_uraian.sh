#!/usr/bin/env bash
# =====================================================================================
# Uji fitur v1.34.0 — KOLOM "SKOR URAIAN" (total skor Uraian/Essai hasil koreksi guru)
#
# Permintaan pemilik: *"Tambahkan total Score Uraian/Essai yang diberikan oleh guru
# (hasil koreksi guru)."* — kolom baru pada **Daftar Nilai Siswa** (`hasil_ujian.php`) dan
# **Laporan Hasil Ujian** (`cetak_hasil.php`), tepat setelah kolom Kosong.
#
# A. Penolong `skor_uraian_peta()` (jumlah skor, maksimum, jumlah butir dikoreksi guru)
# B. Halaman Daftar Nilai: judul kolom, nilai per siswa, ujian tanpa uraian menampilkan "-"
# C. Lembar cetak: kolom + angka sama, `colspan` keadaan kosong, jumlah halaman PDF
# D. Koreksi guru lewat HTTP (koreksi.php) langsung mengubah kolom & Nilai
# E. Hak akses (guru lain / siswa) + konsistensi dengan Nilai
#
# Mode MANDIRI: salinan aplikasi + basis data uji di /tmp (data aplikasi tidak disentuh).
# =====================================================================================
set -u
BASE="${1:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"
LULUS=0; GAGAL=0

SRV_PID=""
if [ -z "$BASE" ]; then
  PORT=""
  for _p in $(seq 8810 8849); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_uraian_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

  cat > "$KERJA/_siap_uraian.php" <<'PHP'
<?php
// Menyiapkan bahan uji SKOR URAIAN pada SALINAN basis data di /tmp.
require __DIR__ . '/inc/init.php';
$now = date('Y-m-d H:i:s');
$sid = (int) val('SELECT id FROM sekolah ORDER BY id LIMIT 1', [], 0);
$sw = function (string $nis): int {
    return (int) val('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [sekolah_id(), $nis], 0)
        ?: (int) val('SELECT id FROM siswa WHERE nis = ?', [$nis], 0);
};
$siswa = all('SELECT id, nis FROM siswa WHERE sekolah_id = ? ORDER BY id', [$sid]);
$sw1 = (int) $siswa[0]['id'];
$sw2 = (int) $siswa[1]['id'];
// Siswa ketiga: tidak menjawab satu pun soal uraian.
$ada3 = one('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, 'UR-003']);
if (!$ada3) {
    q('INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, aktif, status, dibuat)
       VALUES (?,?,?,?,?,?,1,"aktif",?)',
        [$sid, 'UR-003', '00UR-003', 'Citra Tanpa Uraian', 'P',
         (int) val('SELECT id FROM kelas WHERE sekolah_id = ? ORDER BY urutan LIMIT 1', [$sid], 0), $now]);
    $ada3 = one('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, 'UR-003']);
}
$sw3 = (int) $ada3['id'];

$uj = (int) val('SELECT id FROM ujian WHERE sekolah_id = ? ORDER BY id LIMIT 1', [$sid], 0);
q('UPDATE ujian SET judul = ?, kktp = 75, status = "aktif" WHERE id = ?', ['Ujian Beruraian', $uj]);
// Soal: 2 PG (skor 5) + 2 uraian (skor 10 dan 20) -> maks total 40, maks uraian 30.
q('DELETE FROM soal WHERE ujian_id = ?', [$uj]);
$pg = [];
for ($i = 1; $i <= 2; $i++) {
    q('INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?,?)',
        [$sid, $uj, 'pg', 'Soal PG ' . $i, opsi_encode(['A', 'B', 'C', 'D']), '0', 5, null, $i, $now]);
    $pg[] = (int) db()->lastInsertId();
}
q('INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
   VALUES (?,?,?,?,?,?,?,?,?,?)',
    [$sid, $uj, 'uraian', 'Uraikan proses A.', null, 'klorofil cahaya', 10, null, 3, $now]);
$ur1 = (int) db()->lastInsertId();
q('INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
   VALUES (?,?,?,?,?,?,?,?,?,?)',
    [$sid, $uj, 'uraian', 'Uraikan proses B.', null, 'lambung usus', 20, null, 4, $now]);
$ur2 = (int) db()->lastInsertId();

/** Satu sesi selesai + jawaban (PG dijawab benar semua, uraian diberi skor guru). */
$sesi = function (int $swId, array $skorUraian) use ($sid, $uj, $pg, $ur1, $ur2, $now): int {
    q('DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?', [$uj, $swId]);
    q('INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai)
       VALUES (?,?,?,?,?,?,0)', [$sid, $uj, $swId, $now, $now, 'dikumpulkan']);
    $id = (int) db()->lastInsertId();
    foreach ($pg as $s) {
        q('INSERT INTO jawaban (sesi_id, soal_id, jawaban, benar, skor, dijawab, manual) VALUES (?,?,?,?,?,?,0)',
            [$id, $s, '0', 1, 5, $now]);
    }
    foreach ([[$ur1, $skorUraian[0] ?? null], [$ur2, $skorUraian[1] ?? null]] as $d) {
        if ($d[1] === null) { continue; }
        q('INSERT INTO jawaban (sesi_id, soal_id, jawaban, benar, skor, dijawab, manual) VALUES (?,?,?,?,?,?,1)',
            [$id, $d[0], 'Jawaban uraian siswa.', 1, (float) $d[1], $now]);
    }
    sesi_hitung($id);
    return $id;
};
$sesiA = $sesi($sw1, [8.0, 15.0]);   // total uraian 23 dari 30
$sesiB = $sesi($sw2, [6.5, null]);   // hanya butir pertama: 6,5 dari 30
$sesiC = $sesi($sw3, [null, null]);  // tidak menjawab uraian: 0 dari 30

// Ujian KEDUA tanpa soal uraian (kolom harus menampilkan "-").
$uj2 = (int) val('SELECT id FROM ujian WHERE sekolah_id = ? AND judul = ?', [$sid, 'Ujian Tanpa Uraian'], 0);
$guruId = (int) val('SELECT guru_id FROM ujian WHERE id = ?', [$uj], 0);
if ($uj2 <= 0) {
    q('INSERT INTO ujian (sekolah_id, guru_id, judul, jenis_ujian, durasi, status, kktp, dibuat, diubah)
       VALUES (?,?,?,?,?,?,?,?,?)',
        [$sid, $guruId, 'Ujian Tanpa Uraian', 'Ulangan Harian', 60, 'aktif', 75, $now, $now]);
    $uj2 = (int) db()->lastInsertId();
}
q('UPDATE ujian SET guru_id = ? WHERE id = ?', [$guruId, $uj2]);
q('DELETE FROM soal WHERE ujian_id = ?', [$uj2]);
foreach ([1, 2] as $i) {
    q('INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, pembahasan, urutan, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?,?)',
        [$sid, $uj2, 'pg', 'PG tanpa uraian ' . $i, opsi_encode(['A', 'B']), '0', 10, null, $i, $now]);
}
$soal2 = all('SELECT id FROM soal WHERE ujian_id = ? ORDER BY urutan', [$uj2]);
q('DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?', [$uj2, $sw1]);
q('INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai)
   VALUES (?,?,?,?,?,?,0)', [$sid, $uj2, $sw1, $now, $now, 'dikumpulkan']);
$s2 = (int) db()->lastInsertId();
foreach ($soal2 as $s) {
    q('INSERT INTO jawaban (sesi_id, soal_id, jawaban, benar, skor, dijawab, manual) VALUES (?,?,?,?,?,?,0)',
        [$s2, (int) $s['id'], '0', 1, 10, $now]);
}
sesi_hitung($s2);

echo "bahan uji siap: ujian=$uj tanpa_uraian=$uj2 sesi=$sesiA,$sesiB,$sesiC\n";
PHP
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/_siap_uraian.php"
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_uraian_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  LOG="/tmp/cbt_uraian_srv_$$.log"
  APP="$KERJA"
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA"; }
  trap bersihkan EXIT
else
  DB="${CBT_DB:-$DIR/data/cbt.sqlite}"
  LOG="${CBT_LOG:-/dev/null}"
  APP="$DIR"
fi

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidakk(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }
qdb(){
  QB_SQL="$1" php -d extension=pdo -d extension=pdo_sqlite -r \
    '$p=new PDO("sqlite:'"$DB"'"); $r=$p->query(getenv("QB_SQL"))->fetch(PDO::FETCH_NUM); echo $r===false?"":(string)$r[0];'
}
csrf(){
  local hal; hal=$(curl -s -b "$1" -c "$1" "$BASE/$2")
  local t; t=$(printf '%s' "$hal" | grep -o 'name="csrf-token" content="[^"]*"' | head -1 | sed 's/.*content="//;s/"//')
  [ -n "$t" ] || t=$(printf '%s' "$hal" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
  printf '%s' "$t"
}
masuk(){
  rm -f "$1"
  local t; t=$(csrf "$1" login.php)
  curl -s -b "$1" -c "$1" -o /dev/null -d "csrf=$t" -d "username=$2" -d "password=$3" "$BASE/login.php"
}

UJ=$(qdb "SELECT id FROM ujian WHERE judul='Ujian Beruraian' LIMIT 1")
UJ2=$(qdb "SELECT id FROM ujian WHERE judul='Ujian Tanpa Uraian' LIMIT 1")
[ -n "$UJ" ] && [ -n "$UJ2" ] || { echo "Bahan uji tidak lengkap"; exit 1; }
SESI_A=$(qdb "SELECT su.id FROM sesi_ujian su JOIN siswa s ON s.id=su.siswa_id WHERE su.ujian_id=$UJ AND s.nis=(SELECT MIN(nis) FROM siswa WHERE sekolah_id=1) LIMIT 1")

echo "== A. Penolong skor_uraian_peta() =="
cari "$(cat "$APP/inc/helpers.php")" "function skor_uraian_peta" "penolong skor_uraian_peta() tersedia"
cari "$(cat "$APP/inc/helpers.php")" "uraian_skor" "ringkas_nilai() menempelkan skor uraian per baris"
HIT=$(cd "$APP" && CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "inc/init.php";
$_SESSION["sekolah_id"] = 1;
$uj = (int) val("SELECT id FROM ujian WHERE judul = ?", ["Ujian Beruraian"], 0);
$ids = array_map(fn($r) => (int) $r["id"], all("SELECT id FROM sesi_ujian WHERE ujian_id = ?", [$uj]));
$p = skor_uraian_peta($uj, $ids);
$out = [];
foreach (all("SELECT su.id, s.nis FROM sesi_ujian su JOIN siswa s ON s.id = su.siswa_id WHERE su.ujian_id = ? ORDER BY s.nis", [$uj]) as $r) {
    $v = $p[(int) $r["id"]];
    $out[] = $r["nis"] . "=" . rtrim(rtrim(number_format($v["skor"], 2, ".", ""), "0"), ".") . "/" . $v["maks"] . "/" . $v["dikoreksi"] . "/" . ($v["ada"] ? "ada" : "tidak");
}
echo implode(" ", $out);')
cari "$HIT" "/30/2/ada" "skor butir uraian dijumlahkan & maksimum uraian 30 (2 butir dikoreksi)"
cari "$HIT" "/30/1/ada" "siswa yang hanya menjawab satu butir uraian tetap dihitung"
cari "$HIT" "/30/0/ada" "siswa tanpa jawaban uraian = 0 dari 30"
KOSONG=$(cd "$APP" && CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "inc/init.php";
$_SESSION["sekolah_id"] = 1;
$uj = (int) val("SELECT id FROM ujian WHERE judul = ?", ["Ujian Tanpa Uraian"], 0);
$ids = array_map(fn($r) => (int) $r["id"], all("SELECT id FROM sesi_ujian WHERE ujian_id = ?", [$uj]));
$peta = skor_uraian_peta($uj, $ids);
$p = reset($peta);
echo $p["maks"] . "|" . $p["butir"] . "|" . ($p["ada"] ? "ada" : "tidak");')
cek "ujian tanpa soal uraian: maksimum 0, butir 0, ada=tidak" "$KOSONG" "0|0|tidak"

echo "== B. Halaman Daftar Nilai (hasil_ujian.php) =="
GURU=/tmp/cbt_uraian_guru.jar
masuk "$GURU" ahmad guru123
HAL=$(curl -s -b "$GURU" "$BASE/hasil_ujian.php?id=$UJ")
cari "$HAL" ">Skor Uraian<" "judul kolom \"Skor Uraian\" ada"
# Urutan kolom: Skor Uraian setelah Kosong, sebelum Nilai.
URUT=$(printf '%s' "$HAL" | grep -o '<th[^>]*>[^<]*</th>' | sed 's/<[^>]*>//g' | tr '\n' '|' | head -1)
cari "$URUT" "Kosong|Skor Uraian|Nilai" "kolom berada di antara Kosong dan Nilai"
cari "$HAL" "23</b>" "total skor uraian siswa pertama (8 + 15 = 23) tampil"
cari "$HAL" "6,5" "angka desimal ditulis dengan koma (6,5)"
cari "$HAL" "/ 30" "skor maksimum uraian ikut ditampilkan"
cari "$HAL" "butir uraian dikoreksi guru" "keterangan koreksi guru tersedia (tooltip)"
cari "$(cat "$APP/hasil_ujian.php")" 'colspan="11"' "keadaan kosong memakai colspan 11"

HAL2=$(curl -s -b "$GURU" "$BASE/hasil_ujian.php?id=$UJ2")
cari "$HAL2" "Ujian ini tidak memiliki soal uraian" "ujian tanpa uraian: sel bertanda \"-\" dengan keterangan"
cari "$HAL2" "Skor Uraian</th>" "judul kolom tetap ada pada ujian tanpa uraian"

echo "== C. Lembar cetak (cetak_hasil.php) =="
CET=$(curl -s -b "$GURU" "$BASE/cetak_hasil.php?id=$UJ")
cari "$CET" ">Skor Uraian<" "lembar cetak memuat kolom Skor Uraian"
URUTC=$(printf '%s' "$CET" | grep -o '<th[^>]*>[^<]*</th>' | sed 's/<[^>]*>//g' | tr '\n' '|' | head -1)
cari "$URUTC" "Kosong|Skor Uraian|Nilai" "di lembar cetak kolom juga di antara Kosong dan Nilai"
cari "$CET" "<b>23</b> / 30" "angka skor uraian tercetak (23 / 30)"
cari "$CET" "<b>6,5</b> / 30" "siswa yang hanya menjawab satu butir tercetak (6,5 / 30)"
cari "$CET" "<b>0</b> / 30" "siswa tanpa jawaban uraian tercetak (0 / 30)"
cari "$(cat "$APP/cetak_hasil.php")" 'colspan="11"' "keadaan kosong lembar cetak memakai colspan 11"
CET2=$(curl -s -b "$GURU" "$BASE/cetak_hasil.php?id=$UJ2")
cari "$CET2" ">Skor Uraian<" "lembar cetak ujian tanpa uraian tetap berkolom"
# Sel kolom ke-8 (Skor Uraian) pada baris pertama harus "-" bila ujian tanpa soal uraian.
SEL_UJ2=$(printf '%s' "$CET2" | python3 -c '
import re, sys
h = sys.stdin.read()
tr = re.search(r"<tbody>.*?</tbody>", h, re.S)
baris = re.findall(r"<tr>.*?</tr>", tr.group(0) if tr else "", re.S)
tds = re.findall(r"<td[^>]*>(.*?)</td>", baris[0], re.S) if baris else []
bersih = lambda x: re.sub(r"<[^>]+>", "", x).strip()
print(bersih(tds[7]) if len(tds) > 7 else "?")' 2>/dev/null)
cek "lembar cetak ujian tanpa uraian: kolom Skor Uraian berisi \"-\" (bukan 0)" "$SEL_UJ2" "-"
SEL_UJ1=$(printf '%s' "$CET" | python3 -c '
import re, sys
h = sys.stdin.read()
tr = re.search(r"<tbody>.*?</tbody>", h, re.S)
baris = re.findall(r"<tr>.*?</tr>", tr.group(0) if tr else "", re.S)
tds = re.findall(r"<td[^>]*>(.*?)</td>", baris[0], re.S) if baris else []
bersih = lambda x: re.sub(r"<[^>]+>", "", x).strip()
print(bersih(tds[7]) if len(tds) > 7 else "?")' 2>/dev/null)
cek "lembar cetak ujian beruraian: kolom Skor Uraian berisi angka skor" "$SEL_UJ1" "23 / 30"

echo "== D. Koreksi guru mengubah kolom & Nilai =="
NILAI_AWAL=$(qdb "SELECT nilai FROM sesi_ujian WHERE id=$SESI_A")
T=$(csrf "$GURU" "koreksi.php?sesi=$SESI_A")
UR1=$(qdb "SELECT MIN(id) FROM soal WHERE ujian_id=$UJ AND jenis='uraian'")
UR2=$(qdb "SELECT MAX(id) FROM soal WHERE ujian_id=$UJ AND jenis='uraian'")
# Guru menetapkan ulang: butir 1 = 10 (maks), butir 2 = 20 (maks) -> total uraian 30.
curl -s -b "$GURU" -c "$GURU" -o /dev/null -d "csrf=$T" -d "sesi=$SESI_A" \
  -d "skor[$UR1]=10" -d "skor[$UR2]=20" "$BASE/koreksi.php"
HAL=$(curl -s -b "$GURU" "$BASE/hasil_ujian.php?id=$UJ")
cari "$HAL" "30</b>" "setelah dikoreksi total uraian menjadi 30"
NILAI_AKHIR=$(qdb "SELECT nilai FROM sesi_ujian WHERE id=$SESI_A")
cek "Nilai ikut diperbarui (100 = PG 10 + uraian 30 dari maks 40)" "$NILAI_AKHIR" "100"
if [ "$NILAI_AKHIR" != "$NILAI_AWAL" ]; then ok "Nilai berubah dari $NILAI_AWAL menjadi $NILAI_AKHIR"; else no "Nilai tidak berubah setelah koreksi"; fi
cek "jumlah butir dikoreksi guru tercatat 2" "$(qdb "SELECT COUNT(*) FROM jawaban WHERE sesi_id=$SESI_A AND soal_id IN ($UR1,$UR2) AND manual=1")" "2"

echo "== E. Konsistensi & hak akses =="
KONS=$(cd "$APP" && CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "inc/init.php";
$_SESSION["sekolah_id"] = 1;
$uj = (int) val("SELECT id FROM ujian WHERE judul = ?", ["Ujian Beruraian"], 0);
$r = ringkas_nilai($uj);
$beda = 0;
foreach ($r["baris"] as $b) {
    $sesi = one("SELECT * FROM sesi_ujian WHERE id = ?", [(int) $b["id"]]);
    $h = sesi_hitung((int) $b["id"]);
    // skor uraian pada ringkasan harus sama dengan jumlah skor butir uraian pada sesi_hitung
    $uraian = 0.0;
    foreach (soal_ujian($uj) as $s) {
        if ((string) $s["jenis"] !== "uraian") { continue; }
        $j = one("SELECT * FROM jawaban WHERE sesi_id = ? AND soal_id = ?", [(int) $b["id"], (int) $s["id"]]);
        if (!$j || jawaban_nilai_mentah($j["jawaban"]) === null) { continue; }
        $uraian += (float) $j["skor"];
    }
    if (abs($uraian - (float) $b["uraian_skor"]) > 0.001) { $beda++; }
}
echo $beda;')
cek "skor uraian per baris sama dengan jumlah skor butir uraian (0 beda)" "$KONS" "0"

GURU2=/tmp/cbt_uraian_guru2.jar
masuk "$GURU2" siti guru123
H=$(curl -s -b "$GURU2" -o /dev/null -w '%{http_code}' "$BASE/hasil_ujian.php?id=$UJ")
cek "guru lain tidak boleh membuka hasil ujian ini (403)" "$H" "403"
H=$(curl -s -b "$GURU2" -o /dev/null -w '%{http_code}' "$BASE/cetak_hasil.php?id=$UJ")
cek "guru lain tidak boleh mencetak laporan ujian ini (403)" "$H" "403"
SW=/tmp/cbt_uraian_siswa.jar
masuk "$SW" siswa1 siswa123
H=$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' "$BASE/hasil_ujian.php?id=$UJ")
cek "siswa tidak boleh membuka daftar nilai (403)" "$H" "403"
H=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/hasil_ujian.php?id=$UJ")
cek "belum masuk dialihkan (302)" "$H" "302"

echo "== F. Versi, sintaks, log =="
cek "APP_VERSION minimal 1.34.0" "$(php -r 'require "'"$APP"'/inc/config.php"; exit(version_compare(APP_VERSION, "1.34.0", ">=") ? 0 : 1);' && echo ya)" "ya"
for f in hasil_ujian.php cetak_hasil.php inc/helpers.php; do
  if php -l "$APP/$f" >/dev/null 2>&1; then ok "sintaks $f benar"; else no "sintaks $f salah"; fi
done
tidakk "$(cat "$APP/hasil_ujian.php")" "FROM jawaban" "halaman tidak menulis kueri jawaban sendiri (pakai penolong)"
if grep -qiE 'PHP (Warning|Notice|Fatal)|Uncaught' "$LOG" 2>/dev/null; then
  grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' "$LOG" | head -5
  no "tanpa galat PHP pada log server"
else
  ok "tanpa galat PHP pada log server"
fi

echo
echo "== HASIL: $LULUS lulus, $GAGAL gagal =="
[ "$GAGAL" -eq 0 ]
