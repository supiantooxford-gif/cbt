#!/usr/bin/env bash
# =====================================================================================
# Uji fitur v1.35.0 — LIHAT JAWABAN SISWA (`jawaban_siswa.php`)
#
# Permintaan pemilik: *"Tambahkan fitur lihat jawaban siswa. Tujuannya untuk mengetahui jawaban
# per siswanya."* Dibuka lewat tombol **Lihat Jawaban** pada kolom Aksi tabel Daftar Nilai.
#
# A. Tombol "Lihat Jawaban" pada Daftar Nilai + jalan pintas dari halaman Koreksi
# B. Isi halaman: identitas peserta, ringkasan, jawaban & kunci tiap JENIS soal
# C. Penilaian: skor per butir, uraian otomatis vs hasil koreksi guru, butir tidak dijawab
# D. Saringan (semua / salah / kosong) + jumlahnya
# E. Hak akses & anti-IDOR + sinkron dengan Daftar Nilai
# F. Berkas, versi, sintaks, log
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
  for _p in $(seq 8850 8889); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_jawab_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

  cat > "$KERJA/_siap_jawaban.php" <<'PHP'
<?php
// Bahan uji LIHAT JAWABAN SISWA pada SALINAN basis data di /tmp.
require __DIR__ . '/inc/init.php';
$now = date('Y-m-d H:i:s');
$sid = (int) val('SELECT id FROM sekolah ORDER BY id LIMIT 1', [], 0);
$uj = (int) val('SELECT id FROM ujian WHERE sekolah_id = ? ORDER BY id LIMIT 1', [$sid], 0);
$soal = all('SELECT * FROM soal WHERE ujian_id = ? ORDER BY urutan, id', [$uj]);

$sesiBuat = function (int $swId, array $jawab, ?array $skorUraian) use ($sid, $uj, $now): int {
    q('DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?', [$uj, $swId]);
    q('INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai, pelanggaran)
       VALUES (?,?,?,?,?,?,0,2)', [$sid, $uj, $swId, $now, $now, 'dikumpulkan']);
    $id = (int) db()->lastInsertId();
    foreach ($jawab as $soalId => $j) {
        jawaban_simpan($id, (int) $soalId, $j);
    }
    // Koreksi guru untuk butir uraian (manual = 1).
    if ($skorUraian !== null) {
        foreach ($skorUraian as $soalId => $skor) {
            q('UPDATE jawaban SET skor = ?, manual = 1 WHERE sesi_id = ? AND soal_id = ?',
                [(float) $skor, $id, (int) $soalId]);
        }
    }
    sesi_hitung($id);
    return $id;
};

$perJenis = [];
foreach ($soal as $s) {
    $perJenis[(string) $s['jenis']] = (int) $s['id'];
}
$sw1 = (int) val('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, 'S-001'], 0);
$sw2 = (int) val('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, 'S-002'], 0);

// Siswa A: menjawab SEMUA jenis, satu PG salah, isian salah; uraian dikoreksi guru (3 dari 4).
$jawabA = [
    $perJenis['pg']    => 0,          // salah (kunci bukan opsi 0)
    $perJenis['pgk']   => [0, 1],
    $perJenis['bs']    => ['B', 'S'],
    $perJenis['jodoh'] => ['0', '1', '2'],
    $perJenis['isian'] => 'jawaban salah',
    $perJenis['uraian'] => 'Tumbuhan memakai klorofil dan cahaya matahari.',
];
$sesiA = $sesiBuat($sw1, $jawabA, [$perJenis['uraian'] => 3.0]);

// Siswa B: hanya menjawab dua butir; sisanya KOSONG (untuk saringan & label "tidak dijawab").
$jawabB = [
    $perJenis['pg']  => 1,
    $perJenis['pgk'] => [0],
];
$sesiB = $sesiBuat($sw2, $jawabB, null);

// Sekolah lain + sesi miliknya (uji anti-IDOR).
if (!val('SELECT id FROM sekolah WHERE nama = ?', ['MA Sekolah Lain'])) {
    q('INSERT INTO sekolah (nama, jenjang, verifikasi, aktif, tahun_ajaran, semester, kkm, aktivasi, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?)',
        ['MA Sekolah Lain', 'SMP/MTs', 'disetujui', 1, '2025/2026', 'Ganjil', 75, 'permanen', $now]);
}
$sid2 = (int) val('SELECT id FROM sekolah WHERE nama = ?', ['MA Sekolah Lain'], 0);
$uj2 = (int) val('SELECT id FROM ujian WHERE sekolah_id = ? LIMIT 1', [$sid2], 0);
if ($uj2 <= 0) {
    q('INSERT INTO ujian (sekolah_id, judul, jenis_ujian, durasi, status, dibuat, diubah)
       VALUES (?,?,?,?,?,?,?)', [$sid2, 'Ujian Sekolah Lain', 'Ulangan Harian', 60, 'aktif', $now, $now]);
    $uj2 = (int) db()->lastInsertId();
}
// Sekolah lain belum punya kelas — buat satu supaya siswa & sesi sah (FK).
$kelas2 = (int) val('SELECT id FROM kelas WHERE sekolah_id = ? LIMIT 1', [$sid2], 0);
if ($kelas2 <= 0) {
    q('INSERT INTO kelas (sekolah_id, nama, tingkat, urutan, dibuat) VALUES (?,?,?,?,?)',
        [$sid2, 'IX-A', '9', 10, $now]);
    $kelas2 = (int) db()->lastInsertId();
}
$adaSiswa2 = one('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid2, 'LAIN-1']);
if (!$adaSiswa2) {
    q('INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, aktif, status, dibuat)
       VALUES (?,?,?,?,?,?,1,"aktif",?)',
        [$sid2, 'LAIN-1', '00LAIN-1', 'Siswa Sekolah Lain', 'L', $kelas2, $now]);
    $adaSiswa2 = one('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid2, 'LAIN-1']);
}
q('DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?', [$uj2, (int) $adaSiswa2['id']]);
q('INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai)
   VALUES (?,?,?,?,?,?,0)', [$sid2, $uj2, (int) $adaSiswa2['id'], $now, $now, 'dikumpulkan']);
$sesiLain = (int) db()->lastInsertId();

echo "bahan uji siap: sesiA=$sesiA sesiB=$sesiB sesi_lain=$sesiLain ujian=$uj\n";
PHP
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/_siap_jawaban.php"
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_jawab_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  LOG="/tmp/cbt_jawab_srv_$$.log"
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

UJ=$(qdb "SELECT id FROM ujian WHERE sekolah_id=1 ORDER BY id LIMIT 1")
SESI_A=$(qdb "SELECT su.id FROM sesi_ujian su JOIN siswa s ON s.id=su.siswa_id WHERE su.ujian_id=$UJ AND s.nis='S-001' LIMIT 1")
SESI_B=$(qdb "SELECT su.id FROM sesi_ujian su JOIN siswa s ON s.id=su.siswa_id WHERE su.ujian_id=$UJ AND s.nis='S-002' LIMIT 1")
SESI_LAIN=$(qdb "SELECT id FROM sesi_ujian WHERE sekolah_id<>1 LIMIT 1")
[ -n "$SESI_A" ] && [ -n "$SESI_B" ] && [ -n "$SESI_LAIN" ] || { echo "Bahan uji tidak lengkap"; exit 1; }

echo "== A. Jalan masuk fitur =="
GURU=/tmp/cbt_jawab_guru.jar
masuk "$GURU" ahmad guru123
HAL=$(curl -s -b "$GURU" "$BASE/hasil_ujian.php?id=$UJ")
cari "$HAL" "Lihat Jawaban" "tombol \"Lihat Jawaban\" ada di kolom Aksi Daftar Nilai"
cari "$HAL" "jawaban_siswa?sesi=$SESI_A" "tombol menunjuk sesi siswa yang benar"
tidakk "$HAL" 'href="/jawaban_siswa' "tautan tombol relatif (bukan berawalan garis miring)"
KOR=$(curl -s -b "$GURU" "$BASE/koreksi.php?sesi=$SESI_A")
cari "$KOR" "Lihat Semua Jawaban" "halaman Koreksi memberi jalan pintas Lihat Semua Jawaban"

echo "== B. Isi halaman jawaban (semua jenis soal) =="
H=$(curl -s -b "$GURU" -o /dev/null -w '%{http_code}' "$BASE/jawaban_siswa.php?sesi=$SESI_A")
cek "operator/guru dapat membuka (200)" "$H" "200"
HAL=$(curl -s -b "$GURU" "$BASE/jawaban_siswa.php?sesi=$SESI_A")
cari "$HAL" "Jawaban: Rizki Pratama" "judul memuat nama siswa"
cari "$HAL" "S-001" "NIS siswa tampil"
cari "$HAL" "VII-A" "kelas siswa tampil"
cari "$HAL" "Nilai Ujian" "ringkasan nilai ujian tampil"
cari "$HAL" "Benar:" "ringkasan jumlah benar tampil"
cari "$HAL" "Salah:" "ringkasan jumlah salah tampil"
cari "$HAL" "Kosong:" "ringkasan jumlah kosong tampil"
cari "$HAL" "Pelanggaran: 2" "pelanggaran sesi tampil"
cari "$HAL" "Skor Uraian:" "total skor uraian tampil"
cek "kotak \"Jawaban Siswa\" muncul pada setiap butir (6)" \
  "$(printf '%s' "$HAL" | grep -o 'jawab-kotak jawab-siswa' | wc -l | tr -d ' ')" "6"
cek "kotak \"Kunci Jawaban\" muncul pada setiap butir (6)" \
  "$(printf '%s' "$HAL" | grep -o 'jawab-kotak jawab-kunci' | wc -l | tr -d ' ')" "6"
cari "$HAL" "Pilihan Ganda" "jenis Pilihan Ganda tampil"
cari "$HAL" "Pilihan Ganda Kompleks" "jenis PG Kompleks tampil"
cari "$HAL" "Benar / Salah" "jenis Benar/Salah tampil"
cari "$HAL" "Menjodohkan" "jenis Menjodohkan tampil"
cari "$HAL" "Isian Singkat" "jenis Isian Singkat tampil"
cari "$HAL" "Uraian / Essai" "jenis Uraian tampil"
# PG: opsi terpilih berhuruf + teks, dan kuncinya.
cari "$HAL" "A. 86" "opsi PG yang dipilih siswa tampil berhuruf"
cari "$HAL" "B. 96" "opsi kunci PG tampil berhuruf"
# PGK: dua opsi terpilih.
cari "$HAL" "A. 2" "opsi PGK pertama tampil"
# BS: pernyataan + pilihan siswa + kunci ringkas.
cari "$HAL" "2 + 2 = 4 → Benar" "jawaban Benar/Salah per pernyataan tampil"
cari "$HAL" "1. Benar · 2. Salah" "kunci Benar/Salah ditulis ringkas"
# Jodoh: pasangan yang dipilih + kunci.
cari "$HAL" "A. 2 + 2 → 4" "pasangan menjodohkan tampil"
# Isian: jawaban siswa dan kemungkinan kunci.
cari "$HAL" "jawaban salah" "jawaban isian siswa tampil apa adanya"
cari "$HAL" "9 / sembilan" "kemungkinan jawaban isian tampil"
# Uraian: teks jawaban utuh.
cari "$HAL" "Tumbuhan memakai klorofil dan cahaya matahari." "jawaban uraian siswa tampil utuh"

echo "== C. Penilaian per butir =="
cari "$HAL" "Dinilai guru" "butir uraian hasil koreksi guru ditandai \"Dinilai guru\""
cari "$HAL" "Skor 3 / 4" "skor butir uraian hasil koreksi guru (3 / 4) tampil"
cari "$HAL" "Skor 0 / 1" "butir yang salah menampilkan skor 0"
cari "$HAL" "Dinilai otomatis oleh sistem" "butir objektif dijelaskan dinilai otomatis"
cari "$HAL" "ditetapkan sendiri oleh guru" "keterangan koreksi guru pada butir uraian ada"
# Tautan "koreksi sekarang" hanya muncul pada butir uraian yang MASIH otomatis (siswa B).
cari "$(curl -s -b "$GURU" "$BASE/jawaban_siswa.php?sesi=$SESI_B")" "koreksi sekarang" \
  "tautan cepat ke halaman koreksi tersedia (uraian belum dikoreksi)"
cek "jumlah kartu butir = 6" "$(printf '%s' "$HAL" | grep -o 'class="card jawab-kartu"' | wc -l | tr -d ' ')" "6"
cek "judul butir 1..6 berurutan" "$(printf '%s' "$HAL" | grep -o '>Soal [0-9]*<' | sed 's/[^0-9]//g' | tr '\n' ',')" "1,2,3,4,5,6,"

echo "== D. Saringan jawaban =="
cari "$HAL" "Semua (6)" "saringan Semua berjumlah 6"
cari "$HAL" "Salah (2)" "saringan Salah berjumlah 2 (PG & isian)"
cari "$HAL" "Kosong (0)" "siswa A tidak punya butir kosong"
SALAH=$(curl -s -b "$GURU" "$BASE/jawaban_siswa.php?sesi=$SESI_A&saring=salah")
cek "saringan salah menyisakan 2 kartu" "$(printf '%s' "$SALAH" | grep -o 'class="card jawab-kartu"' | wc -l | tr -d ' ')" "2"
tidakk "$SALAH" ">Soal 2<" "butir yang benar tidak ikut pada saringan salah"
HALB=$(curl -s -b "$GURU" "$BASE/jawaban_siswa.php?sesi=$SESI_B")
cari "$HALB" "Kosong (4)" "siswa B: 4 butir tidak dijawab"
cari "$HALB" "(tidak dijawab)" "butir tanpa jawaban diberi keterangan \"(tidak dijawab)\""
KOSONG=$(curl -s -b "$GURU" "$BASE/jawaban_siswa.php?sesi=$SESI_B&saring=kosong")
cek "saringan kosong siswa B menyisakan 4 kartu" "$(printf '%s' "$KOSONG" | grep -o 'class="card jawab-kartu"' | wc -l | tr -d ' ')" "4"
cari "$(curl -s -b "$GURU" "$BASE/jawaban_siswa.php?sesi=$SESI_B&saring=zzz")" "Semua (6)" \
  "saringan tak dikenal diabaikan (tetap semua)"

echo "== E. Hak akses, anti-IDOR, sinkron dengan Daftar Nilai =="
H=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/jawaban_siswa.php?sesi=$SESI_A")
cek "belum masuk dialihkan (302)" "$H" "302"
GURU2=/tmp/cbt_jawab_guru2.jar
masuk "$GURU2" siti guru123
H=$(curl -s -b "$GURU2" -o /dev/null -w '%{http_code}' "$BASE/jawaban_siswa.php?sesi=$SESI_A")
cek "guru lain tidak boleh melihat ujian ini (403)" "$H" "403"
SW=/tmp/cbt_jawab_siswa.jar
masuk "$SW" siswa2 siswa123
H=$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' "$BASE/jawaban_siswa.php?sesi=$SESI_A")
cek "siswa tidak boleh membuka jawaban (403)" "$H" "403"
H=$(curl -s -b "$GURU" -o /dev/null -w '%{http_code}' "$BASE/jawaban_siswa.php?sesi=$SESI_LAIN")
cek "sesi sekolah lain ditolak (302 kembali ke daftar)" "$H" "302"
H=$(curl -s -b "$GURU" -o /dev/null -w '%{http_code}' "$BASE/jawaban_siswa.php?sesi=999999")
cek "sesi tak dikenal dialihkan (302)" "$H" "302"

KONS=$(cd "$APP" && CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "inc/init.php";
require "inc/jawaban.php";
$_SESSION["sekolah_id"] = 1;
$uj = (int) val("SELECT id FROM ujian WHERE sekolah_id = 1 ORDER BY id LIMIT 1", [], 0);
$barisUjian = one("SELECT * FROM ujian WHERE id = ?", [$uj]);
$r = ringkas_nilai($uj);
$beda = 0;
foreach ($r["baris"] as $b) {
    $jwb = jawaban_sesi((int) $b["id"]);
    $skor = 0.0;
    foreach (soal_ujian($uj) as $s) {
        $x = jawaban_siswa_butir($s, $jwb[(int) $s["id"]] ?? null, $barisUjian, (int) $b["id"]);
        $skor += $x["skor"];
    }
    // Total skor butir yang DITAMPILKAN harus sama dengan skor yang dipakai mesin ujian.
    $h = sesi_hitung((int) $b["id"]);
    if (abs($skor - (float) $h["skor"]) > 0.001) { $beda++; }
}
echo $beda;')
cek "total skor butir yang ditampilkan = skor sesi_hitung() (0 beda)" "$KONS" "0"


echo "== F. Berkas, versi, sintaks, log =="
cari "$(cat "$APP/inc/jawaban.php")" "function jawaban_siswa_butir" "modul inc/jawaban.php tersedia"
cari "$(cat "$APP/jawaban_siswa.php")" "require_once __DIR__ . '/inc/jawaban.php'" "halaman memakai modul bersama"
cek "APP_VERSION minimal 1.35.0" "$(php -r 'require "'"$APP"'/inc/config.php"; exit(version_compare(APP_VERSION, "1.35.0", ">=") ? 0 : 1);' && echo ya)" "ya"
for f in jawaban_siswa.php inc/jawaban.php hasil_ujian.php koreksi.php; do
  if php -l "$APP/$f" >/dev/null 2>&1; then ok "sintaks $f benar"; else no "sintaks $f salah"; fi
done
tidakk "$(cat "$APP/jawaban_siswa.php")" 'href="/' "tanpa tautan berawalan garis miring"
cari "$(cat "$APP/inc/layout.php")" 'assets/style.css?v=' "aset memakai versi APP_VERSION"
if grep -qiE 'PHP (Warning|Notice|Fatal)|Uncaught' "$LOG" 2>/dev/null; then
  grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' "$LOG" | head -5
  no "tanpa galat PHP pada log server"
else
  ok "tanpa galat PHP pada log server"
fi

echo
echo "== HASIL: $LULUS lulus, $GAGAL gagal =="
[ "$GAGAL" -eq 0 ]
