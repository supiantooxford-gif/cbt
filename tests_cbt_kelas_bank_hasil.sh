#!/usr/bin/env bash
# =====================================================================================
# CBT v1.31.0 — KOLOM KELAS PADA REKAP HASIL UJIAN + SARINGAN KELAS PADA BANK SOAL
#
#   Permintaan pemilik (dua kotak merah pada tangkapan layar):
#     (1) halaman "Hasil & Analisis" — tambahkan kolom KELAS di antara SOAL dan PESERTA;
#     (2) halaman "Bank Soal" — tambahkan saringan KELAS di bawah kotak
#         "Cari Pertanyaan / Pembahasan".
#
# Yang diuji:
#   A. hasil.php: kolom Kelas ada TEPAT di antara Soal & Peserta, isinya kelas sasaran ujian
#      ("VII-A, VII-B"), "-" bila ujian belum punya kelas, colspan keadaan kosong ikut 11,
#      akun guru tetap hanya melihat ujiannya sendiri.
#   B. bank_soal.php: kotak saringan Kelas tepat di bawah kotak cari, benar-benar menyaring
#      (VII-A / VII-B / kelas tanpa ujian), kelas sekolah lain DIABAIKAN (anti-IDOR),
#      kombinasi saringan, dan pembatas "milik guru sendiri" tetap berlaku.
#   C. Unduhan Word & lembar cetak ikut tersaring + label "Kelas: …" pada lembar cetak.
#   D. Hak akses, versi, sintaks, tanpa tautan absolut.
#
# Mode MANDIRI: salinan aplikasi + basis data uji di /tmp (data aplikasi TIDAK disentuh).
# Pemakaian: bash tests_cbt_kelas_bank_hasil.sh [BASE_URL]
# =====================================================================================
set -u
BASE="${1:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"
LULUS=0; GAGAL=0
PHPX="php -d extension=pdo -d extension=pdo_sqlite"

SRV_PID=""
if [ -z "$BASE" ]; then
  PORT=""
  for _p in $(seq 8810 8849); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port uji yang bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_kelas_bh_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" $PHPX "$KERJA/fixture_cbt.php" >/dev/null
  # Keadaan uji: ujian 2 (VII-B saja), ujian 3 (TANPA kelas), ujian milik SITI (VII-A saja),
  # dan satu kelas VII-C yang belum punya ujian sama sekali.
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
  $uB = $buat("Asesmen Khusus Kelas B", $ahmad, [$kb], "Soal khusus kelas B");
  $uT = $buat("Asesmen Tanpa Kelas", $ahmad, [], "Soal tanpa kelas sasaran");
  $uS = $buat("Asesmen Milik Siti", $siti, [$ka], "Soal milik Siti Aminah");
  q("INSERT INTO kelas (sekolah_id, nama, tingkat, urutan, dibuat) VALUES (?,?,?,?,?)", [$sid, "VII-C", "7", 30, $now]);
  echo "siap: ujianB=$uB ujianTanpaKelas=$uT ujianSiti=$uS kelasA=$ka kelasB=$kb\n";'
  $PHPX -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_kelas_bh_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do
    curl -s -o /dev/null "$BASE/login.php" && break
    sleep 0.4
  done
  DB="$KERJA/data/cbt.sqlite"
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; [ "${CBT_SIMPAN:-0}" = "1" ] || rm -rf "$KERJA"; }
  trap bersihkan EXIT
else
  DB="${CBT_DB:-$DIR/data/cbt.sqlite}"
fi

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidakk(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }
sql(){ $PHPX -r '
$p=new PDO("sqlite:'"$DB"'"); $q=$p->query("'"$1"'"); echo ($q?$q->fetchColumn():"0");'; }

csrf(){
  local hal; hal=$(curl -s -b "$1" -c "$1" "$BASE/$2")
  local t; t=$(printf '%s' "$hal" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
  [ -n "$t" ] || t=$(printf '%s' "$hal" | grep -o 'name="csrf-token" content="[^"]*"' | head -1 | sed 's/.*content="//;s/"//')
  printf '%s' "$t"
}
masuk(){ rm -f "$1"; local t; t=$(csrf "$1" login.php)
  curl -s -b "$1" -c "$1" -o /dev/null -d "csrf=$t" -d "username=$2" -d "password=$3" "$BASE/login.php"; }
hal(){ curl -s -b "$1" "$BASE/$2"; }

echo "== 0. Persiapan =="
SID=$(sql "SELECT id FROM sekolah ORDER BY id LIMIT 1")
KA=$(sql "SELECT id FROM kelas WHERE nama='VII-A' ORDER BY id LIMIT 1")
KB=$(sql "SELECT id FROM kelas WHERE nama='VII-B' ORDER BY id LIMIT 1")
KC=$(sql "SELECT id FROM kelas WHERE nama='VII-C' ORDER BY id LIMIT 1")
UJ1=$(sql "SELECT id FROM ujian WHERE judul='Ulangan Harian Matematika' ORDER BY id LIMIT 1")
UJB=$(sql "SELECT id FROM ujian WHERE judul='Asesmen Khusus Kelas B' ORDER BY id LIMIT 1")
UJT=$(sql "SELECT id FROM ujian WHERE judul='Asesmen Tanpa Kelas' ORDER BY id LIMIT 1")
cek "tiga kelas uji tersedia" "$([ -n "$KA" ] && [ -n "$KB" ] && [ -n "$KC" ] && echo ya)" "ya"
cek "tiga ujian uji tersedia" "$([ -n "$UJ1" ] && [ -n "$UJB" ] && [ -n "$UJT" ] && echo ya)" "ya"
cek "kelas VII-C belum punya ujian" "$(sql "SELECT COUNT(*) FROM ujian_kelas WHERE kelas_id=$KC")" "0"

JO=/tmp/cbt_kelas_op.jar; JG=/tmp/cbt_kelas_ahmad.jar; JS=/tmp/cbt_kelas_siti.jar; JX=/tmp/cbt_kelas_siswa.jar
rm -f /tmp/cbt_kelas_*.jar
masuk "$JO" operator1 sandi12345
masuk "$JG" ahmad guru123
masuk "$JS" siti guru123
masuk "$JX" siswa1 siswa123
cek "operator dapat masuk" "$(curl -s -b "$JO" -o /dev/null -w '%{http_code}' "$BASE/index.php")" "200"
cek "guru dapat masuk" "$(curl -s -b "$JG" -o /dev/null -w '%{http_code}' "$BASE/index.php")" "200"

echo "== A. Rekap Hasil Ujian: kolom KELAS (hasil.php) =="
H=$(hal "$JO" hasil.php)
cari "$H" "<th>Kelas</th>" "judul kolom Kelas ada"
URUT=$(printf '%s' "$H" | grep -o '<th[^>]*>\(Soal\|Kelas\|Peserta\)</th>' | head -3 | sed 's/<[^>]*>//g' | paste -sd'-')
cek "urutan kolom Soal - Kelas - Peserta" "$URUT" "Soal-Kelas-Peserta"
cari "$H" "VII-A, VII-B" "ujian dua kelas menampilkan 'VII-A, VII-B'"
cari "$H" "Asesmen Khusus Kelas B" "ujian kedua tampil pada rekap"
# Baris ujian tanpa kelas harus berisi "-" pada kolom Kelas (5 sel pertama: No, Ujian, Mapel, Kelas, Soal)
B_TANPA=$(printf '%s' "$H" | tr -d '\n' | grep -o 'Asesmen Tanpa Kelas.\{0,900\}' | head -1)
cari "$B_TANPA" '<td>-</td>' "ujian tanpa kelas sasaran ditandai '-'"
cari "$(cat "$DIR/hasil.php")" 'colspan="11"' "keadaan kosong memakai colspan 11 (bukan 10)"
tidakk "$(cat "$DIR/hasil.php")" 'colspan="10"' "sumber hasil.php tidak lagi memakai colspan 10"
tidakk "$H" 'href="/' "tidak ada tautan absolut"
HG=$(hal "$JG" hasil.php)
cari "$HG" "Ulangan Harian Matematika" "guru melihat ujiannya sendiri pada rekap"
tidakk "$HG" "Asesmen Milik Siti" "guru TIDAK melihat ujian guru lain pada rekap"
cari "$HG" "VII-A, VII-B" "kolom Kelas tetap tampil pada akun guru"

echo "== B. Bank Soal: saringan KELAS =="
BS=$(hal "$JO" bank_soal.php)
cari "$BS" 'name="kelas"' "kotak saringan Kelas ada"
cari "$BS" '<label>Kelas</label>' "label 'Kelas' ada"
cari "$BS" '<option value="0">- semua -</option>' "pilihan '- semua -' ada"
cari "$BS" "9 soal ditampilkan" "tanpa saringan: sembilan soal"
# Letak kotak: HARUS di bawah isian cari (sesuai kotak merah pemilik)
XP=$(printf '%s' "$BS" | grep -o 'name="cari"' | head -1 >/dev/null; printf '%s' "$BS" | tr '\n' ' ' | grep -o 'name="cari".*name="kelas"' | wc -c)
if [ "$XP" -gt 0 ]; then ok "kotak Kelas berada SETELAH kotak cari"; else no "kotak Kelas berada SETELAH kotak cari"; fi
YA=$(printf '%s' "$BS" | tr '\n' ' ' | grep -o 'name="kelas".*name="mapel"' | wc -c)
if [ "$YA" -gt 0 ]; then ok "kotak Kelas berada SEBELUM Mata Pelajaran"; else no "kotak Kelas berada SEBELUM Mata Pelajaran"; fi
cari "$BS" ">VII-A<" "pilihan kelas VII-A ada"
cari "$BS" ">VII-C<" "pilihan kelas VII-C ada"

B1=$(hal "$JO" "bank_soal.php?kelas=$KA")
cari "$B1" "7 soal ditampilkan" "saringan VII-A: 7 soal (6 ujian utama + 1 ujian siti)"
cari "$B1" "Soal milik Siti Aminah" "saringan VII-A memuat soal ujian kelas VII-A"
tidakk "$B1" "Soal khusus kelas B" "saringan VII-A TIDAK memuat soal kelas VII-B"
tidakk "$B1" "Soal tanpa kelas sasaran" "saringan VII-A TIDAK memuat ujian tanpa kelas"
cari "$B1" "selected" "pilihan kelas tetap terpilih setelah menyaring"
B2=$(hal "$JO" "bank_soal.php?kelas=$KB")
cari "$B2" "7 soal ditampilkan" "saringan VII-B: 7 soal"
cari "$B2" "Soal khusus kelas B" "saringan VII-B memuat soal ujian kelas VII-B"
tidakk "$B2" "Soal milik Siti Aminah" "saringan VII-B TIDAK memuat soal kelas VII-A"
B3=$(hal "$JO" "bank_soal.php?kelas=$KC")
cari "$B3" "0 soal ditampilkan" "kelas tanpa ujian: 0 soal"
cari "$B3" "Belum ada soal pada saringan ini" "keadaan kosong tampil untuk kelas tanpa ujian"
# Kelas milik sekolah lain / tidak ada → saringan DIABAIKAN (bukan dipakai menyaring)
B4=$(hal "$JO" "bank_soal.php?kelas=999999")
cari "$B4" "9 soal ditampilkan" "kelas tak dikenal diabaikan (seluruh soal tetap tampil)"
B5=$(hal "$JO" "bank_soal.php?kelas=$KA&jenis=uraian")
cari "$B5" "1 soal ditampilkan" "saringan kelas + jenis soal dapat digabung"
B6=$(hal "$JO" "bank_soal.php?kelas=$KA&ujian=$UJB")
cari "$B6" "0 soal ditampilkan" "saringan kelas + ujian sumber yang tak cocok = 0 soal"

echo "== C. Pembatas milik guru tetap berlaku bersama saringan kelas =="
BSG=$(hal "$JG" "bank_soal.php?kelas=$KA")
cari "$BSG" "6 soal ditampilkan" "guru melihat 6 soal pada kelas yang disaring"
tidakk "$BSG" "Soal milik Siti Aminah" "guru tetap TIDAK melihat soal guru lain pada kelas yang sama"
BSS=$(hal "$JS" "bank_soal.php?kelas=$KA")
cari "$BSS" "Soal milik Siti Aminah" "guru pemilik melihat soalnya sendiri"
tidakk "$BSS" "Hasil 12 x 8 adalah" "guru tetap TIDAK melihat soal guru lain walau kelasnya sama"
BSS2=$(hal "$JS" "bank_soal.php?kelas=$KB")
tidakk "$BSS2" "Soal khusus kelas B" "saringan kelas tidak membuka soal guru lain"

echo "== D. Unduhan Word & lembar cetak ikut tersaring =="
H2=$(curl -s -b "$JO" -o /tmp/cbt_kelas_b.docx -w '%{http_code}' "$BASE/bank_soal_word.php?kelas=$KB")
cek "unduh Word (200)" "$H2" "200"
W=$(python3 -c "
import zipfile
z=zipfile.ZipFile('/tmp/cbt_kelas_b.docx'); x=z.read('word/document.xml').decode()
print('%s|%s|%s' % ('Soal khusus kelas B' in x, 'Soal milik Siti Aminah' in x, 'Kelas: VII-B' in x))")
cek "Word kelas VII-B: memuat soal kelas B, tanpa soal kelas A, label kelas" "$W" "True|False|True"
CET=$(hal "$JO" "cetak_bank_soal.php?kelas=$KB")
cari "$CET" "Kelas: VII-B" "lembar cetak menuliskan label 'Kelas: VII-B'"
cari "$CET" "Soal khusus kelas B" "lembar cetak memuat soal kelas VII-B"
tidakk "$CET" "Soal milik Siti Aminah" "lembar cetak tidak memuat soal kelas lain"

echo "== E. Hak akses, versi, sintaks =="
cek "siswa ditolak pada hasil.php (403)" "$(curl -s -b "$JX" -o /dev/null -w '%{http_code}' "$BASE/hasil.php")" "403"
cek "siswa ditolak pada bank_soal.php (403)" "$(curl -s -b "$JX" -o /dev/null -w '%{http_code}' "$BASE/bank_soal.php")" "403"
cek "tamu dialihkan pada hasil.php (302)" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/hasil.php")" "302"
cek "tamu dialihkan pada bank_soal.php (302)" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/bank_soal.php")" "302"
# Versi MINIMAL (bukan angka mati): setiap perbaikan wajib menaikkan APP_VERSION, jadi uji ini
# tidak boleh gagal hanya karena versinya sudah naik lagi (mis. v1.33.0).
VER=$(php -r 'preg_match("/APP_VERSION\x27,\s*\x27([^\x27]+)/", file_get_contents("'"$DIR"'/inc/config.php"), $m); echo $m[1] ?? "?";')
cek "APP_VERSION minimal 1.31.0 (dapat: $VER)" "$(php -r 'exit(version_compare("'"$VER"'", "1.31.0", ">=") ? 0 : 1);' && echo ya)" "ya"
SINT=$(for f in hasil.php bank_soal.php inc/bank_soal.php inc/helpers.php; do php -l "$DIR/$f" >/dev/null || echo "$f"; done)
cek "sintaks berkas yang diubah bersih" "$SINT" ""
cari "$(cat "$DIR/inc/helpers.php")" "function ujian_kelas_teks" "helper ujian_kelas_teks() tersedia (satu sumber)"
tidakk "$(cat "$DIR/hasil.php")" "FROM ujian_kelas" "hasil.php tidak menulis query ujian_kelas sendiri"

echo
echo "== Ringkasan =="
echo "  LULUS: $LULUS   GAGAL: $GAGAL"
[ "$GAGAL" -eq 0 ] && echo "  SEMUA PEMERIKSAAN LULUS" || echo "  ADA PEMERIKSAAN YANG GAGAL"
exit $([ "$GAGAL" -eq 0 ] && echo 0 || echo 1)
