#!/usr/bin/env bash
# =====================================================================================
# CBT v1.24.0 — PEMISAHAN DATA MILIK GURU (permintaan pemilik)
#
#   "Pada akun guru jangan tampilkan daftar ujian guru lain atau bank soal guru lain. Pada akun
#    guru yang ditampilkan adalah daftar ujian dan Bank soal milik dia sendiri. Yang bisa melihat
#    semu adalah operator."
#
# Yang diuji:
#   A. Guru TANPA ujian (siti): dashboard tidak memuat ujian guru lain & kartu Ujian/Sesi
#      Selesai/Perlu Koreksi bernilai 0; menu Ujian & Bank Soal kosong.
#   B. Guru PEMILIK (ahmad): hanya melihat ujian & soal MILIKNYA; saringan "Guru Penyusun"
#      disembunyikan.
#   C. OPERATOR: melihat SELURUH ujian & bank soal sekolah.
#   D. Isolasi DUA ARAH: siti membuat ujian + soal sendiri → ahmad tidak melihatnya (dan sebaliknya).
#   E. UNDUHAN & CETAK ikut terbatas (bank_soal_word.php, cetak_bank_soal.php) — termasuk bila URL
#      saringan diubah-ubah (?guru=<id guru lain>, ?ujian=<ujian guru lain>).
#   F. Hak akses per ujian tetap (anti-IDOR), versi, sintaks, tanpa tautan absolut.
#   G. Akun guru yang belum tertaut ke baris guru (guru_id kosong) tetap tidak melihat data guru lain.
#
# Mode MANDIRI: salinan aplikasi + basis data uji di /tmp (data aplikasi TIDAK disentuh).
# Pemakaian: bash tests_cbt_bank_guru.sh [BASE_URL]   (BASE_URL hanya bila server uji sudah ada)
# =====================================================================================
set -u
BASE="${1:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"
APPVER="$(php -r 'preg_match("/APP_VERSION\x27,\s*\x27([^\x27]+)/", file_get_contents("'"$DIR"'/inc/config.php"), $m); echo $m[1] ?? "?";')"
LULUS=0; GAGAL=0

SRV_PID=""
if [ -z "$BASE" ]; then
  PORT=""
  for _p in $(seq 8770 8799); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port uji yang bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_bg_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_bg_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do
    curl -s -o /dev/null "$BASE/login.php" && break
    sleep 0.4
  done
  DB="$KERJA/data/cbt.sqlite"
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; echo "salinan uji: $KERJA"; [ "${CBT_SIMPAN:-0}" = "1" ] || rm -rf "$KERJA"; }
  trap bersihkan EXIT
else
  DB="${CBT_DB:-$DIR/data/cbt.sqlite}"
fi

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidakk(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }
sql(){ php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:'"$DB"'"); $q=$p->query("'"$1"'"); echo ($q?$q->fetchColumn():"0");'; }

csrf(){
  local hal; hal=$(curl -s -b "$1" -c "$1" "$BASE/$2")
  local t; t=$(printf '%s' "$hal" | grep -o 'name="csrf-token" content="[^"]*"' | head -1 | sed 's/.*content="//;s/"//')
  [ -n "$t" ] || t=$(printf '%s' "$hal" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
  printf '%s' "$t"
}
masuk(){ rm -f "$1"; local t; t=$(csrf "$1" login.php)
  curl -s -b "$1" -c "$1" -o /dev/null -d "csrf=$t" -d "username=$2" -d "password=$3" "$BASE/login.php"; }
hal(){ curl -s -b "$1" "$BASE/$2"; }

echo "== 0. Persiapan =="
GURU_AHMAD=$(sql "SELECT id FROM guru WHERE nip='G-001'")
GURU_SITI=$(sql "SELECT id FROM guru WHERE nip='G-002'")
UJ_AHMAD=$(sql "SELECT id FROM ujian WHERE guru_id=$GURU_AHMAD ORDER BY id LIMIT 1")
SISWA1=$(sql "SELECT id FROM siswa WHERE nis='S-001'")
SID=$(sql "SELECT id FROM sekolah ORDER BY id LIMIT 1")
cek "dua guru uji tersedia" "$([ -n "$GURU_AHMAD" ] && [ -n "$GURU_SITI" ] && [ "$GURU_AHMAD" != "$GURU_SITI" ] && echo ya)" "ya"
cek "ujian milik guru pemilik ada" "$([ -n "$UJ_AHMAD" ] && [ "$UJ_AHMAD" -gt 0 ] && echo ya)" "ya"
# Satu sesi selesai + perlu koreksi pada ujian MILIK AHMAD (untuk menguji angka dashboard).
sql "INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, status, nilai, perlu_koreksi)
     VALUES ($SID, $UJ_AHMAD, $SISWA1, 'selesai', 80, 1)" >/dev/null

JG=/tmp/cbt_bg_ahmad.jar; JS=/tmp/cbt_bg_siti.jar; JO=/tmp/cbt_bg_op.jar
rm -f /tmp/cbt_bg_*.jar
masuk "$JG" ahmad guru123
masuk "$JS" siti guru123
masuk "$JO" operator1 sandi12345
cek "guru pemilik dapat masuk" "$(curl -s -b "$JG" -o /dev/null -w '%{http_code}' "$BASE/index.php")" "200"
cek "guru kedua dapat masuk" "$(curl -s -b "$JS" -o /dev/null -w '%{http_code}' "$BASE/index.php")" "200"
cek "operator dapat masuk" "$(curl -s -b "$JO" -o /dev/null -w '%{http_code}' "$BASE/index.php")" "200"

echo "== A. Guru TANPA ujian (siti) =="
IJ=$(hal "$JS" index.php)
cari "$IJ" "Ujian Terbaru" "dashboard guru tetap menampilkan kartu Ujian Terbaru"
tidakk "$IJ" "Ulangan Harian Matematika" "ujian guru lain TIDAK tampil di dashboard"
cari "$IJ" "Hanya ujian yang Anda buat" "keterangan 'hanya ujian Anda' tampil"
cari "$IJ" "Ujian</span><b>0</b>" "kartu Ujian guru tanpa ujian = 0"
cari "$IJ" "Sesi Selesai</span><b>0</b>" "kartu Sesi Selesai = 0 (sesi guru lain tidak dihitung)"
cari "$IJ" "Perlu Koreksi</span><b>0</b>" "kartu Perlu Koreksi = 0 (koreksi guru lain tidak dihitung)"

UJ=$(hal "$JS" ujian.php)
cari "$UJ" "Daftar Ujian" "halaman Ujian & Soal terbuka"
tidakk "$UJ" "Ulangan Harian Matematika" "daftar ujian guru lain TIDAK tampil"
cari "$UJ" "ujian (milik Anda)" "keterangan '(milik Anda)' tampil"

BS=$(hal "$JS" bank_soal.php)
cari "$BS" "Kumpulan Soal" "halaman Bank Soal terbuka"
tidakk "$BS" "Hasil 12 x 8 adalah" "soal guru lain TIDAK tampil di bank soal"
tidakk "$BS" "Kunci Jawaban:" "tidak ada kunci jawaban guru lain yang bocor"
cari "$BS" "ketBankGuru" "keterangan bank soal milik sendiri tampil"
cari "$BS" "ujian yang Anda buat sendiri" "keterangan menyebut soal dari ujian sendiri"
cari "$BS" "akun" "keterangan menyebut akun operator"
tidakk "$BS" 'name="guru"' "saringan 'Guru Penyusun' disembunyikan pada akun guru"
cari "$BS" "0 soal ditampilkan (milik Anda)" "jumlah soal bank = 0"

echo "== B. Saringan URL tidak bisa dipakai membuka soal guru lain (siti) =="
B1=$(hal "$JS" "bank_soal.php?guru=$GURU_AHMAD")
tidakk "$B1" "Hasil 12 x 8 adalah" "?guru=<guru lain> tidak membocorkan soal"
B2=$(hal "$JS" "bank_soal.php?ujian=$UJ_AHMAD")
tidakk "$B2" "Hasil 12 x 8 adalah" "?ujian=<ujian guru lain> tidak membocorkan soal"
B3=$(hal "$JS" "bank_soal.php?cari=Hasil")
tidakk "$B3" "Hasil 12 x 8 adalah" "pencarian kata kunci tidak membocorkan soal"

echo "== C. Unduhan Word & lembar cetak ikut terbatas (siti) =="
H=$(curl -s -b "$JS" -o /tmp/cbt_bg_siti.docx -w '%{http_code}' "$BASE/bank_soal_word.php?guru=$GURU_AHMAD")
cek "unduh Word bank soal (200)" "$H" "200"
cek "berkas Word berupa ZIP" "$(head -c 2 /tmp/cbt_bg_siti.docx)" "PK"
W=$(python3 -c "
import zipfile
z=zipfile.ZipFile('/tmp/cbt_bg_siti.docx')
x=z.read('word/document.xml').decode()
print('%d|%s|%s' % (x.count('Kunci Jawaban:'), 'Hasil 12 x 8' in x, 'Tidak ada soal' in x))")
cek "Word guru tanpa soal: 0 kunci, tanpa soal guru lain, ada pesan kosong" "$W" "0|False|True"
CET=$(hal "$JS" "cetak_bank_soal.php?guru=$GURU_AHMAD")
tidakk "$CET" "Hasil 12 x 8 adalah" "lembar cetak tidak memuat soal guru lain"
cari "$CET" "Tidak ada soal pada saringan yang dipilih" "lembar cetak menyatakan tidak ada soal"

echo "== D. Guru PEMILIK (ahmad) melihat karya sendiri =="
IJA=$(hal "$JG" index.php)
cari "$IJA" "Ulangan Harian Matematika" "ujian milik sendiri tampil di dashboard"
cari "$IJA" "Sesi Selesai</span><b>1</b>" "kartu Sesi Selesai menghitung sesi ujian sendiri"
cari "$IJA" "Perlu Koreksi</span><b>1</b>" "kartu Perlu Koreksi menghitung koreksi ujian sendiri"
BSA=$(hal "$JG" bank_soal.php)
cari "$BSA" "Hasil 12 x 8 adalah" "soal milik sendiri tampil di bank soal"
cari "$BSA" "6 soal ditampilkan" "enam soal milik sendiri terhitung"
tidakk "$BSA" 'name="guru"' "saringan 'Guru Penyusun' juga disembunyikan bagi pemilik"
UJA=$(hal "$JG" ujian.php)
cari "$UJA" "Ulangan Harian Matematika" "ujian milik sendiri tampil di Ujian & Soal"
H=$(curl -s -b "$JG" -o /tmp/cbt_bg_ahmad.docx -w '%{http_code}' "$BASE/bank_soal_word.php")
cek "unduh Word bank soal milik sendiri (200)" "$H" "200"
W2=$(python3 -c "
import zipfile
z=zipfile.ZipFile('/tmp/cbt_bg_ahmad.docx')
x=z.read('word/document.xml').decode()
print('%d|%s' % (x.count('Kunci Jawaban:'), 'Hasil 12 x 8' in x))")
cek "Word pemilik memuat enam kunci jawaban & soalnya" "$W2" "6|True"

echo "== E. OPERATOR melihat SELURUHNYA =="
IJO=$(hal "$JO" index.php)
cari "$IJO" "Ulangan Harian Matematika" "operator melihat ujian guru di dashboard"
tidakk "$IJO" "Hanya ujian yang Anda buat" "operator tidak dibatasi keterangan guru"
BSO=$(hal "$JO" bank_soal.php)
cari "$BSO" "6 soal ditampilkan" "operator melihat enam soal (seluruh sekolah)"
cari "$BSO" "Hasil 12 x 8 adalah" "operator melihat soal guru mana pun"
cari "$BSO" "Guru Penyusun" "saringan 'Guru Penyusun' tersedia untuk operator"
cari "$BSO" 'name="guru"' "kotak saringan guru ada pada akun operator"
tidakk "$BSO" "ketBankGuru" "keterangan 'milik sendiri' tidak dipasang pada operator"
UJO=$(hal "$JO" ujian.php)
cari "$UJO" "Ulangan Harian Matematika" "operator melihat ujian guru pada Ujian & Soal"
tidakk "$UJO" "milik Anda" "operator tidak diberi keterangan '(milik Anda)'"

echo "== F. Isolasi DUA ARAH: siti membuat ujian + soal sendiri =="
T=$(csrf "$JS" "ujian_edit.php")
H=$(curl -s -b "$JS" -c "$JS" -o /dev/null -w '%{http_code}' \
  -d "csrf=$T" -d 'aksi=simpan' --data-urlencode 'judul=Asesmen Bahasa Inggris' \
  -d 'mapel_id=1' -d 'jenis_ujian=Ulangan Harian' -d 'durasi=45' -d 'kelas[]=1' -d 'tampilkan_hasil=1' \
  "$BASE/ujian_edit.php")
cek "siti membuat ujian (302)" "$H" "302"
UJ_SITI=$(sql "SELECT id FROM ujian WHERE guru_id=$GURU_SITI ORDER BY id DESC LIMIT 1")
cek "ujian siti tersimpan" "$([ -n "$UJ_SITI" ] && [ "$UJ_SITI" -gt 0 ] && echo ya)" "ya"
T=$(csrf "$JS" "soal_edit.php?ujian=$UJ_SITI")
H=$(curl -s -b "$JS" -c "$JS" -o /dev/null -w '%{http_code}' \
  -d "csrf=$T" -d "ujian=$UJ_SITI" -d 'jenis=pg' --data-urlencode 'pertanyaan=Soal milik Siti Aminah' \
  --data-urlencode 'skor=1' --data-urlencode 'opsi_pg[]=A' --data-urlencode 'opsi_pg[]=B' -d 'kunci_pg=0' \
  "$BASE/soal_edit.php")
cek "siti menambah soal (302)" "$H" "302"
BS_SITI=$(hal "$JS" bank_soal.php)
cari "$BS_SITI" "Soal milik Siti Aminah" "siti melihat soalnya sendiri"
tidakk "$BS_SITI" "Hasil 12 x 8 adalah" "siti tetap tidak melihat soal ahmad"
BS_AHMAD=$(hal "$JG" bank_soal.php)
tidakk "$BS_AHMAD" "Soal milik Siti Aminah" "ahmad tidak melihat soal siti"
cari "$BS_AHMAD" "Hasil 12 x 8 adalah" "ahmad tetap melihat soalnya sendiri"
IJA2=$(hal "$JG" index.php)
tidakk "$IJA2" "Asesmen Bahasa Inggris" "ujian siti tidak tampil pada dashboard ahmad"
UJA2=$(hal "$JG" ujian.php)
tidakk "$UJA2" "Asesmen Bahasa Inggris" "ujian siti tidak tampil pada Ujian & Soal ahmad"
BSO2=$(hal "$JO" bank_soal.php)
cari "$BSO2" "Soal milik Siti Aminah" "operator melihat soal siti"
cari "$BSO2" "Hasil 12 x 8 adalah" "operator juga melihat soal ahmad"
cekB=$(hal "$JO" "bank_soal.php?guru=$GURU_SITI")
cari "$cekB" "Soal milik Siti Aminah" "operator dapat menyaring bank soal per guru"
tidakk "$cekB" "Hasil 12 x 8 adalah" "saringan per guru pada operator benar-benar menyaring"
CET_AHMAD=$(hal "$JG" "cetak_bank_soal.php?ujian=$UJ_SITI")
tidakk "$CET_AHMAD" "Soal milik Siti Aminah" "cetak: ?ujian=<ujian guru lain> tidak membocorkan soal"

echo "== G. Akun guru yang BELUM tertaut ke baris guru (guru_id kosong) =="
# Kasus tepi penting: penjaga `$batasGuru > 0` akan membuat akun guru tanpa data guru diperlakukan
# seperti operator (melihat SELURUH sekolah). Penjaga sekarang memakai PERAN → harus kosong.
GN=/tmp/cbt_bg_gurutnp.jar
CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$DIR"'/inc/init.php";
q("INSERT INTO users (sekolah_id, nama, username, password, role, guru_id, siswa_id, aktif, dibuat)
   VALUES (?,?,?,?,?,?,?,1,?)",
  ['"$SID"', "Guru Tanpa Data", "gurutnp", password_hash("guru123", PASSWORD_DEFAULT), "guru", null, null,
   date("Y-m-d H:i:s")]);' >/dev/null
masuk "$GN" gurutnp guru123
cek "akun guru tanpa data guru dapat masuk (200)" \
  "$(curl -s -b "$GN" -o /dev/null -w '%{http_code}' "$BASE/index.php")" "200"
IGN=$(hal "$GN" index.php)
tidakk "$IGN" "Ulangan Harian Matematika" "guru tanpa data guru TIDAK melihat ujian guru lain"
tidakk "$IGN" "Asesmen Bahasa Inggris" "guru tanpa data guru tidak melihat ujian guru mana pun"
cari "$IGN" "Ujian</span><b>0</b>" "kartu Ujian akun itu = 0 (bukan angka seluruh sekolah)"
BSGN=$(hal "$GN" bank_soal.php)
tidakk "$BSGN" "Hasil 12 x 8 adalah" "bank soal akun itu tidak memuat soal guru lain"
tidakk "$BSGN" 'name="guru"' "saringan 'Guru Penyusun' tetap tersembunyi bagi akun itu"
cari "$BSGN" "ketBankGuru" "keterangan terbatas tetap tampil pada akun itu"

echo "== H. Hak akses & anti-IDOR tetap =="
cek "siti tidak boleh mengelola ujian ahmad (403)" \
  "$(curl -s -b "$JS" -o /dev/null -w '%{http_code}' "$BASE/ujian_edit.php?id=$UJ_AHMAD")" "403"
cek "ahmad tidak boleh mengelola ujian siti (403)" \
  "$(curl -s -b "$JG" -o /dev/null -w '%{http_code}' "$BASE/ujian_edit.php?id=$UJ_SITI")" "403"
cek "siti tidak boleh membuka analisis ujian ahmad (403)" \
  "$(curl -s -b "$JS" -o /dev/null -w '%{http_code}' "$BASE/hasil_ujian.php?id=$UJ_AHMAD")" "403"
cek "tamu dialihkan dari Bank Soal (302)" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/bank_soal.php")" "302"
SW=/tmp/cbt_bg_siswa.jar
masuk "$SW" siswa1 siswa123
cek "siswa ditolak pada Bank Soal (403)" \
  "$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' "$BASE/bank_soal.php")" "403"
cek "siswa ditolak pada unduhan Word (403)" \
  "$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' "$BASE/bank_soal_word.php")" "403"

echo "== I. Versi, sintaks, kerapian =="
# Versi dibandingkan dengan ANGKA MINIMAL fitur (bukan angka mati) supaya kenaikan APP_VERSION
# berikutnya tidak membuat uji ini gagal — aturan pemilik: setiap perbaikan menaikkan versi.
MINVER="1.24.0"
cek "APP_VERSION minimal $MINVER" "$(printf '%s\n%s\n' "$MINVER" "$APPVER" | sort -V | tail -1)" "$APPVER"
cari "$BS" "?v=$APPVER" "aset memakai ?v= versi terbaru"
for f in inc/bank_soal.php bank_soal.php bank_soal_word.php cetak_bank_soal.php index.php; do
  cek "sintaks $f" "$(php -l "$DIR/$f" 2>&1 | grep -c 'No syntax errors')" "1"
done
tidakk "$BS" 'href="/' "Bank Soal tanpa tautan absolut"
tidakk "$BS" 'src="/' "Bank Soal tanpa aset absolut"
tidakk "$IJA" 'href="/' "Dashboard guru tanpa tautan absolut"
cari "$BS" "bank_soal_word" "tombol unduh Word memakai tautan relatif"
cari "$BS" "cetak_bank_soal" "tombol cetak memakai tautan relatif"

echo
echo "===== HASIL: $LULUS lulus, $GAGAL gagal ====="
[ "$GAGAL" -eq 0 ] || exit 1
