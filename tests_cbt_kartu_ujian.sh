#!/usr/bin/env bash
# =====================================================================================
# Uji fitur v1.4.0:
#   A. SANDI SIAP-BAGI pada menu Data Siswa (tetapkan sandi; hanya tersimpan di sesi)
#   B. CETAK KARTU UJIAN (Nama, Jenis Kelamin, Kelas, Akun, Password) — 2x4 kartu per A4
#   C. CETAK DATA SISWA memuat kolom Password SETELAH kolom Akun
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
  for _p in $(seq 8680 8719); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_ku_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
  # tambah beberapa siswa supaya kartu uji punya isi lebih banyak
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
  require "'"$KERJA"'/inc/init.php";
  for ($i = 1; $i <= 6; $i++) {
    $nis = "KU000$i";
    if (!val("SELECT id FROM siswa WHERE sekolah_id = 1 AND nis = ?", [$nis])) {
      q("INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, wali, aktif, status, dibuat)
         VALUES (1,?,?,?,?,1,"Wali $i",1,"aktif",?)",
        [$nis, "00$nis", "Kartu Uji $i", ($i % 2 ? "L" : "P"), date("Y-m-d H:i:s")]);
      $sid = (int) db()->lastInsertId();
      q("INSERT INTO users (sekolah_id, nama, username, password, role, siswa_id, aktif, dibuat)
         VALUES (1,?,?,?,?,?,1,?)", ["Kartu Uji $i", "kartu$i", password_hash("siswa123", PASSWORD_DEFAULT), "siswa", $sid, date("Y-m-d H:i:s")]);
    }
  }
  echo "siswa uji tambahan siap\n";' >/dev/null
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_ku_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA"; }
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
masuk(){
  rm -f "$1"
  local t; t=$(csrf "$1" login.php)
  curl -s -b "$1" -c "$1" -o /dev/null -d "csrf=$t" -d "username=$2" -d "password=$3" "$BASE/login.php"
}

OP=/tmp/cbt_ku_op.jar
masuk "$OP" operator1 sandi12345

# Hak akses diperiksa SEBELUM penetapan sandi massal: penetapan itu memang mengganti sandi
# seluruh siswa (termasuk akun siswa uji), sehingga login siswa harus dilakukan lebih dahulu.
SW=/tmp/cbt_ku_sw.jar
masuk "$SW" siswa1 siswa123
H=$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' "$BASE/cetak_kartu_ujian.php")
cek "siswa tidak boleh mencetak kartu ujian (403)" "$H" "403"
H=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/cetak_kartu_ujian.php")
cek "belum masuk dialihkan (302)" "$H" "302"

echo "== A. Sandi siap-bagi pada Data Siswa =="
H=$(curl -s -b "$OP" -o /tmp/cbt_ku_list.html -w '%{http_code}' "$BASE/siswa.php")
cek "halaman Data Siswa (200)" "$H" "200"
LIST=$(cat /tmp/cbt_ku_list.html)
cari "$LIST" "Sandi Akun untuk Dibagikan" "kartu sandi siap-bagi tampil"
cari "$LIST" "Satu akun dipakai untuk semua mata ujian" "penjelasan: satu akun untuk semua mata ujian"
cari "$LIST" "Memakai NIS siswa" "pilihan sandi permanen (memakai NIS) tersedia"
cari "$LIST" "acak" "pilihan sandi acak sekali pakai tetap ada"
cari "$LIST" "Cetak Kartu Ujian" "tombol Cetak Kartu Ujian tampil"
# tanpa sandi: kartu ujian mengarahkan kembali dengan pesan
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code} %{redirect_url}' "$BASE/cetak_kartu_ujian.php")
cari "$H" "siswa#cardSandiSiswa" "kartu ujian menolak dicetak sebelum sandi disiapkan (dialihkan)"
# lingkup SEMUA wajib SETUJUI
T=$(csrf "$OP" siswa.php)
curl -s -L -b "$OP" -c "$OP" -o /tmp/cbt_ku_konf.html -d "csrf=$T" -d 'aksi=sandi_siap' -d 'mode=acak' -d 'lingkup=semua' "$BASE/siswa.php"
cari "$(cat /tmp/cbt_ku_konf.html)" "ketik SETUJUI" "lingkup SEMUA tanpa konfirmasi ditolak"
# setelah penolakan, sandi akun TIDAK berubah (masih memakai sandi awal siswa123)
MASIH=$(php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:'"$DB"'");
$r = $p->query("SELECT u.password FROM users u JOIN siswa s ON s.id = u.siswa_id WHERE u.sekolah_id = 1 ORDER BY u.id LIMIT 1")->fetchColumn();
echo password_verify("siswa123", (string) $r) ? "masih-awal" : "berubah";')
cek "sandi tidak berubah saat konfirmasi kurang" "$MASIH" "masih-awal"
# tetapkan sandi acak untuk semua siswa (dengan konfirmasi)
T=$(csrf "$OP" siswa.php)
curl -s -L -b "$OP" -c "$OP" -o /tmp/cbt_ku_set.html -d "csrf=$T" -d 'aksi=sandi_siap' -d 'mode=acak' \
  -d 'lingkup=semua' -d 'konfirmasi=SETUJUI' "$BASE/siswa.php"
SET=$(cat /tmp/cbt_ku_set.html)
cari "$SET" "sandi ditetapkan\|Sandi Akun untuk Dibagikan" "sandi berhasil ditetapkan"
cari "$SET" "kotak-kode" "daftar sandi ditampilkan pada halaman"
JUMLAH_SANDI=$(printf '%s' "$SET" | grep -o 'id="sandi[0-9]*"' | wc -l)
if [ "$JUMLAH_SANDI" -gt 0 ]; then ok "daftar sandi memuat $JUMLAH_SANDI baris"; else no "daftar sandi kosong"; fi
# sandi benar-benar mengganti kata sandi akun (verifikasi hash di salinan)
VERIF=$(php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:'"$DB"'");
$r = $p->query("SELECT u.password FROM users u JOIN siswa s ON s.id = u.siswa_id WHERE u.sekolah_id = 1 ORDER BY u.id LIMIT 1")->fetchColumn();
echo password_verify("siswa123", (string) $r) ? "lama" : "sudah-diganti";')
cek "kata sandi akun benar-benar diganti (bukan sandi lama)" "$VERIF" "sudah-diganti"
# kata sandi TIDAK ditulis ke basis data dalam bentuk teks biasa
TEKS=$(php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:'"$DB"'");
$n = 0;
foreach ($p->query("SELECT password FROM users WHERE sekolah_id = 1") as $r) {
  if (strlen((string) $r["password"]) < 40) { $n++; }
}
echo $n;')
cek "tidak ada kata sandi yang disimpan sebagai teks biasa" "$TEKS" "0"

echo "== B. CETAK KARTU UJIAN =="
H=$(curl -s -b "$OP" -o /tmp/cbt_ku_kartu.html -w '%{http_code}' "$BASE/cetak_kartu_ujian.php")
cek "halaman kartu ujian (200)" "$H" "200"
KARTU=$(cat /tmp/cbt_ku_kartu.html)
for isi in "KARTU PESERTA UJIAN" "Jenis Kelamin" "Kelas" "Akun" "Password"; do
  cari "$KARTU" "$isi" "kartu ujian memuat isi: $isi"
done
cari "$KARTU" "ku-sheet" "kartu disusun dalam kisi (grid) lembar A4"
cari "$KARTU" "ku-sandi" "sandi tercetak pada kartu"
cari "$KARTU" "print-color-adjust" "warna kartu ikut tercetak"
JML_KARTU=$(printf '%s' "$KARTU" | grep -o 'class="ku-kartu"' | wc -l)
if [ "$JML_KARTU" -ge 2 ]; then ok "jumlah kartu pada lembar: $JML_KARTU"; else no "kartu tidak terbentuk ($JML_KARTU)"; fi
cari "$KARTU" "berlaku untuk <b>semua mata ujian</b>" "kartu menyebut kredensial berlaku untuk semua mata ujian"
# saringan kelas dihormati
KELAS=$(sql "SELECT id FROM kelas ORDER BY id LIMIT 1")
H=$(curl -s -b "$OP" "$BASE/cetak_kartu_ujian.php?kelas=$KELAS")
JML2=$(printf '%s' "$H" | grep -o 'class="ku-kartu"' | wc -l)
if [ "$JML2" -le "$JML_KARTU" ]; then ok "saringan kelas mempersempit kartu ($JML2 dari $JML_KARTU)"; else no "saringan kelas tidak bekerja"; fi

echo "== B2. SATU LEMBAR A4 = 8 KARTU, TIDAK ADA YANG TERPOTONG (v1.29.0) =="
# Permintaan pemilik: *"Pastikan ketika dicetak 1 kertas A4 muat 8 kartu dan tidak ada yang
# terpotong"*. Dulu SEMUA kartu ada dalam SATU wadah sehingga baris ke-5 terbelah batas halaman.
# Sekarang kartu dipecah per 8 menjadi lembar A4 TETAP (`.ku-lembar` 210 x 296 mm +
# `page-break-after`), jadi batas halaman selalu jatuh di antara dua lembar.
APPK="${KERJA:-$DIR}"
JML_LEMBAR=$(printf '%s' "$KARTU" | grep -o 'class="ku-lembar"' | wc -l)
LEMBAR_HARAP=$(( (JML_KARTU + 7) / 8 ))
cek "kartu dipecah per 8 menjadi lembar A4" "$JML_LEMBAR" "$LEMBAR_HARAP"
cari "$KARTU" "height:296mm" "tinggi lembar A4 tetap (296 mm)"
cari "$KARTU" "page-break-after:always" "batas halaman dipaksa di antara lembar"
cari "$KARTU" "grid-template-rows:repeat(4,62mm)" "susunan 4 baris x 62 mm per lembar"
cari "$KARTU" "grid-template-columns:repeat(2,90mm)" "susunan 2 kolom x 90 mm per lembar"
# tiap lembar memuat MAKSIMAL 8 kartu (dihitung per <section>)
MAKS=$(printf '%s' "$KARTU" | tr -d '\n' | sed 's/<section class="ku-lembar"/\n&/g' \
  | awk '/<section class="ku-lembar"/{n=gsub(/class="ku-kartu"/,"&"); if(n>m) m=n} END{print m+0}')
if [ "$MAKS" -le 8 ] && [ "$MAKS" -ge 2 ]; then ok "kartu terbanyak dalam satu lembar: $MAKS (maks 8)"; else no "satu lembar memuat $MAKS kartu (harus <= 8)"; fi
cari "$KARTU" "<b>$JML_LEMBAR lembar A4</b>" "keterangan menyebut jumlah lembar A4"

echo "== B3. DESAIN BARU v1.36.0 (pita kuning + tosca, foto sudut bulat, garis bawah padat) =="
# Permintaan pemilik: *"Desain kartu ujian buat seperti contoh tapi isi tetap sama seperti sekarang
# (jangan dirubah). Hanya desain kartu yang dirubah seperti contoh"* — contohnya: pita KUNING
# bersegi miring + TOSCA di tepi ATAS & BAWAH, logo + nama lembaga + alamat pada bagian kuning,
# "Semester ... Tahun Ajaran ..." (putih) pada bagian tosca, FOTO bersudut bulat berbingkai tosca,
# judul besar "KARTU PESERTA UJIAN" tosca, dan isian "label : nilai" bergaris bawah PADAT.
# Keputusan pemilik: kartu TETAP 8 per lembar A4 (90 x 62 mm) + warna PERSIS contoh.
for bagian in "ku-pita ku-pita-atas" "ku-pita ku-pita-bawah" "ku-judul-kartu" "ku-foto" "ku-isian" "ku-qr-kotak"; do
  cari "$KARTU" "$bagian" "desain kartu memuat bagian: $bagian"
done
tidakk "$KARTU" "ku-gel" "gelombang desain lama (navy) sudah tidak dipakai"
tidakk "$KARTU" "border-radius:50%" "foto bulat desain lama sudah tidak dipakai"
tidakk "$KARTU" "dotted" "garis titik-titik desain lama sudah tidak dipakai"
cari "$KARTU" "background:#F6CE43" "pita memakai kuning #F6CE43 (persis contoh)"
cari "$KARTU" "background:#3E97AC" "pita memakai tosca #3E97AC (persis contoh)"
cari "$KARTU" "color:#2C8299" "judul kartu berwarna tosca #2C8299"
cari "$KARTU" "border-bottom:.28mm solid" "nilai isian bergaris bawah padat"
cari "$KARTU" "border-radius:2.2mm" "foto kartu bersudut bulat (bukan bulat penuh)"
cari "$KARTU" "border:.85mm solid #3E97AC" "foto kartu berbingkai tosca"
cari "$KARTU" "ku-kepala-ujian" "pita kanan atas memakai bagian khusus semester/tahun ajaran"
cari "$KARTU" "Semester Ganjil Tahun Ajaran 2025/2026" "pita kanan atas memuat semester & tahun ajaran"
cari "$KARTU" "NPSN 111222" "baris kecil di bawah nama lembaga (NPSN bila alamat kosong)"
cari "$KARTU" "ku-catatan" "catatan kaki kartu tetap ada"
cek "lima isian per kartu" "$(printf '%s' "$KARTU" | grep -o 'class=\"ku-isian\"' | wc -l)" "$((JML_KARTU * 5))"
cek "setiap kartu punya kotak foto" "$(printf '%s' "$KARTU" | grep -o 'class=\"ku-foto\"' | wc -l)" "$JML_KARTU"
# siswa tanpa foto → huruf awal nama; siswa berfoto → <img> di kotak foto
AWAL=$(printf '%s' "$KARTU" | grep -o 'class="ku-foto-awal">[A-Za-z]*<' | head -1 | sed 's/.*>//;s/<//')
if [ -n "$AWAL" ]; then ok "kartu siswa tanpa foto memakai huruf awal nama ($AWAL)"; else no "huruf awal nama tidak tercetak"; fi

# ---- BARCODE QR: satu kode per kartu, isinya DATA SISWA (nama, kelas, NIS) ----
cek "setiap kartu punya barcode QR" "$(printf '%s' "$KARTU" | grep -o 'class="ku-qr"' | wc -l)" "$JML_KARTU"
CBT_DB_FILE="$DB" APPK="$APPK" php -d extension=pdo -d extension=pdo_sqlite > /tmp/cbt_ku_qr.txt <<'PHP'
<?php
require getenv('APPK') . '/inc/init.php';
require getenv('APPK') . '/inc/qr.php';
$r = one("SELECT sw.*, k.nama AS kelas FROM siswa sw LEFT JOIN kelas k ON k.id = sw.kelas_id
          WHERE sw.sekolah_id = 1 AND sw.aktif = 1 AND sw.status = 'aktif'
          ORDER BY k.urutan, k.nama, sw.nama LIMIT 1");
$teks = "Nama: " . $r['nama'] . "\nKelas: " . ((string) ($r['kelas'] ?: '-'))
      . "\nNIS: " . ((string) ($r['nis'] ?: ($r['nisn'] ?: '-')));
$m = qr_matriks($teks);
echo "TEKS:" . str_replace("\n", " | ", $teks) . "\n";
echo "VIEWBOX:" . (count($m) + 8) . "\n";
echo "PATH:" . qr_svg($teks, 'ku-qr', 'x', 4) . "\n";
PHP
QR_TEKS=$(grep '^TEKS:' /tmp/cbt_ku_qr.txt | sed 's/^TEKS://')
QR_VB=$(grep '^VIEWBOX:' /tmp/cbt_ku_qr.txt | sed 's/^VIEWBOX://')
QR_HARAP=$(grep '^PATH:' /tmp/cbt_ku_qr.txt | sed 's/^PATH://' | grep -o 'd="[^"]*"' | head -1)
if [ -n "$QR_HARAP" ]; then ok "matriks QR dapat dihitung dari data siswa"; else no "matriks QR tidak dapat dihitung"; fi
cari "$KARTU" "$QR_HARAP" "barcode QR pada kartu berisi DATA SISWA yang benar"
cari "$QR_TEKS" "Nama:" "isi QR memakai label Nama"
cari "$QR_TEKS" "Kelas:" "isi QR memakai label Kelas"
cari "$QR_TEKS" "NIS:" "isi QR memakai label NIS"
cari "$KARTU" "viewBox=\"0 0 $QR_VB $QR_VB\"" "kode QR memakai zona tenang 4 modul (siap dipindai kamera)"
tidakk "$QR_TEKS" "assword" "isi QR TIDAK memuat kata sandi"
tidakk "$QR_TEKS" "http" "isi QR bukan tautan/alamat"
echo "== C. CETAK DATA SISWA + kolom Password =="
H=$(curl -s -b "$OP" -o /tmp/cbt_ku_ds.html -w '%{http_code}' "$BASE/cetak_siswa.php")
cek "halaman cetak data siswa (200)" "$H" "200"
DS=$(cat /tmp/cbt_ku_ds.html)
cari "$DS" "<th>Password</th>" "kolom Password ada pada cetak data siswa"
# urutan: Password harus SETELAH Akun
URUT=$(printf '%s' "$DS" | tr -d '\n' | grep -o '<th>Akun</th><th>Password</th>' | head -1)
cek "kolom Password tepat SETELAH kolom Akun" "$URUT" "<th>Akun</th><th>Password</th>"
cari "$DS" "sandi tercetak" "ringkasan menyebut jumlah sandi tercetak"
cari "$DS" "tidak dapat ditampilkan lagi" "catatan keamanan pada lembar cetak"
# jumlah kolom tabel konsisten (th vs td baris data)
TH=$(printf '%s' "$DS" | sed -n '/<thead>/,/<\/thead>/p' | grep -o '<th[ >]' | wc -l)
cek "jumlah kolom judul = 12" "$TH" "12"
# tanpa sandi (sesi operator lain) kolom Password tetap ada & bertanda "-"
OP2=/tmp/cbt_ku_op2.jar
masuk "$OP2" admin admin123
curl -s -b "$OP2" -c "$OP2" -o /dev/null "$BASE/sekolah.php?masuk=1"
H2=$(curl -s -b "$OP2" "$BASE/cetak_siswa.php")
cari "$H2" "<th>Password</th>" "kolom Password tetap ada pada sesi yang belum menyiapkan sandi"
cari "$H2" 'color:#777">-<' "sandi kosong ditandai tanda hubung"
cari "$H2" "belum disiapkan" "catatan cara menyiapkan sandi tampil"

echo "== D. KREDENSIAL PERMANEN: satu akun untuk SEMUA mata ujian (v1.21.0) =="
# Permintaan pemilik: "Nama pengguna/user dan sandi yang diberikan operator ke siswa bisa dipakai
# untuk login aplikasi (semua mata ujian) tanpa perlu generate setiap akan ujian. Hanya token
# setiap mapel yang dibuat berbeda setiap ujian."
# Cara kerjanya: sandi baku = NIS siswa (dihitung dari data, `users.sandi_info='nis'`), sehingga
# sandi dapat DICETAK ULANG kapan saja tanpa menetapkan sandi baru.
T=$(csrf "$OP" siswa.php)
curl -s -L -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d 'aksi=sandi_siap' -d 'mode=nis' \
  -d 'lingkup=semua' -d 'konfirmasi=SETUJUI' "$BASE/siswa.php"
JML_AKTIF=$(sql "SELECT COUNT(*) FROM siswa WHERE sekolah_id = 1 AND aktif = 1")
cek "semua siswa aktif memakai sandi baku NIS" \
  "$(sql "SELECT COUNT(*) FROM users u JOIN siswa s ON s.id = u.siswa_id WHERE u.sekolah_id = 1 AND u.sandi_info = 'nis'")" "$JML_AKTIF"
# sandi akun benar-benar = NIS (NIS "S-001" < 6 karakter → sandi baku "siswaS-001")
COCOK=$(DBU="$DB" UN="siswa1" SANDI="siswaS-001" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DBU"));
$st = $p->prepare("SELECT password FROM users WHERE username = ?");
$st->execute([getenv("UN")]);
$h = (string) $st->fetchColumn();
echo $h !== "" && password_verify(getenv("SANDI"), $h) ? "cocok" : "tidak";')
cek "kata sandi akun siswa = NIS siswa" "$COCOK" "cocok"
# Sesi operator BARU (tanpa menyiapkan sandi apa pun) tetap dapat mencetak akun + sandi.
OP3=/tmp/cbt_ku_op3.jar
masuk "$OP3" operator1 sandi12345

# Tombol "Bersihkan dari Sesi" HANYA membersihkan daftar di sesi — TIDAK boleh mengubah sandi
# (dulu aksi ini tidak terjangkau sehingga justru menetapkan sandi acak baru secara diam-diam).
T=$(csrf "$OP3" siswa.php)
BERSIH=$(curl -s -L -b "$OP3" -c "$OP3" -d "csrf=$T" -d 'aksi=sandi_lupakan' "$BASE/siswa.php")
cari "$BERSIH" "sandi siswa TIDAK diubah" "tombol Bersihkan dari Sesi bekerja tanpa mengubah sandi"
MASIH2=$(DBU="$DB" UN="siswa1" SANDI="siswaS-001" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DBU"));
$st = $p->prepare("SELECT password FROM users WHERE username = ?");
$st->execute([getenv("UN")]);
$h = (string) $st->fetchColumn();
echo $h !== "" && password_verify(getenv("SANDI"), $h) ? "tetap" : "berubah";')
cek "sandi TIDAK berubah setelah daftar sandi dibersihkan dari sesi" "$MASIH2" "tetap"

H=$(curl -s -b "$OP3" -o /tmp/cbt_ku_kartu3.html -w '%{http_code}' "$BASE/cetak_kartu_ujian.php")
cek "kartu ujian tercetak tanpa menyiapkan sandi baru (200)" "$H" "200"
KARTU3=$(cat /tmp/cbt_ku_kartu3.html)
cari "$KARTU3" "siswaS-001" "sandi permanen tercetak dari data siswa (tanpa generate ulang)"
cari "$KARTU3" "sandi permanen" "kartu menyebut sandi bersifat permanen"
# Menekan "Tetapkan Sandi" lagi (meniru sebelum ujian berikutnya) TIDAK mengubah sandi.
T=$(csrf "$OP3" siswa.php)
curl -s -L -b "$OP3" -c "$OP3" -o /dev/null -d "csrf=$T" -d 'aksi=sandi_siap' -d 'mode=nis' \
  -d 'lingkup=semua' -d 'konfirmasi=SETUJUI' "$BASE/siswa.php"
MASIH=$(DBU="$DB" UN="siswa1" SANDI="siswaS-001" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DBU"));
$st = $p->prepare("SELECT password FROM users WHERE username = ?");
$st->execute([getenv("UN")]);
$h = (string) $st->fetchColumn();
echo $h !== "" && password_verify(getenv("SANDI"), $h) ? "tetap" : "berubah";')
cek "menetapkan ulang sandi baku TIDAK membatalkan sandi yang sudah dibagikan" "$MASIH" "tetap"
# UJIAN KEDUA (mata pelajaran lain) dibuat pada salinan: akun yang sama harus tetap bisa dipakai.
KERJA_APP="$KERJA" CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite <<'PHP' >/dev/null
<?php
require getenv('KERJA_APP') . '/inc/init.php';
$uj = one('SELECT * FROM ujian WHERE sekolah_id = 1 ORDER BY id LIMIT 1');
$ada = val('SELECT id FROM ujian WHERE sekolah_id = 1 AND judul = ?', ['Ujian Kedua (Mapel Lain)']);
if (!$ada) {
    q('INSERT INTO ujian (sekolah_id, mapel_id, guru_id, judul, keterangan, jenis_ujian, durasi,
            acak_soal, acak_opsi, tampilkan_hasil, status, dibuat, diubah)
       VALUES (?,?,?,?,?,?,?,0,0,1,?,?,?)',
        [1, (int) $uj['mapel_id'], (int) $uj['guru_id'], 'Ujian Kedua (Mapel Lain)', '', 'Ujian Sekolah', 60,
            'aktif', date('Y-m-d H:i:s'), date('Y-m-d H:i:s')]);
    $id2 = (int) db()->lastInsertId();
    foreach (all('SELECT kelas_id FROM ujian_kelas WHERE ujian_id = ?', [(int) $uj['id']]) as $uk) {
        q('INSERT OR IGNORE INTO ujian_kelas (ujian_id, kelas_id) VALUES (?, ?)', [$id2, (int) $uk['kelas_id']]);
    }
    q('INSERT INTO soal (sekolah_id, ujian_id, jenis, pertanyaan, opsi, jawaban, skor, urutan, dibuat)
       VALUES (1,?,?,?,?,?,1,10,?)',
        [$id2, 'pg', 'Soal mapel lain', '["A","B"]', '0', date('Y-m-d H:i:s')]);
}
PHP
UJ2=$(sql "SELECT id FROM ujian WHERE sekolah_id = 1 AND judul = 'Ujian Kedua (Mapel Lain)'")
cek "ujian kedua tersedia pada salinan uji" "$([ -n "$UJ2" ] && echo ada)" "ada"
SW2=/tmp/cbt_ku_sw2.jar
masuk "$SW2" siswa1 siswaS-001
# index.php pada akun siswa memang mengalihkan ke daftar ujian (302) — yang diperiksa di sini:
# login BERHASIL (dialihkan ke ujian_siswa.php, bukan kembali ke halaman masuk).
LOGIN_OK=$(curl -s -b "$SW2" -c "$SW2" -o /dev/null -w '%{http_code} %{redirect_url}' "$BASE/index.php")
cari "$LOGIN_OK" '^302 .*ujian_siswa' "siswa masuk dengan akun yang sama (bukan akun per ujian)"
DAFTAR_UJIAN=$(curl -s -b "$SW2" -c "$SW2" "$BASE/ujian_siswa.php")
cari "$DAFTAR_UJIAN" "Ulangan Harian Matematika" "ujian pertama tampil untuk akun itu"
cari "$DAFTAR_UJIAN" "Ujian Kedua (Mapel Lain)" "ujian kedua (mapel lain) juga tampil untuk akun yang SAMA"
cek "ujian kedua dapat dibuka dengan akun yang sama" \
  "$(curl -s -b "$SW2" -c "$SW2" -o /dev/null -w '%{http_code}' "$BASE/kerjakan.php?id=$UJ2")" "200"
# Sandi yang sudah diganti sendiri oleh siswa tidak lagi dicetak (dan tidak dapat dibaca lagi).
# Prasyarat: sesi ujian siswa dihapus pada SALINAN — selama sesi berjalan, akun siswa terkunci pada
# halaman pengerjaan sehingga POST ke akun.php dialihkan (gerbang_ujian_siswa).
# (Kutip tunggal di dalam SQL tidak boleh ditulis pada blok php -r di skrip bash → pakai heredoc.)
CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite <<'PHP'
<?php
$p = new PDO('sqlite:' . getenv('CBT_DB_FILE'));
$swid = (int) $p->query("SELECT id FROM siswa WHERE nis = 'S-001'")->fetchColumn();
$p->exec('DELETE FROM jawaban WHERE sesi_id IN (SELECT id FROM sesi_ujian WHERE siswa_id = ' . $swid . ')');
$p->exec('DELETE FROM sesi_ujian WHERE siswa_id = ' . $swid);
PHP
T=$(csrf "$SW2" akun.php)
curl -s -b "$SW2" -c "$SW2" -o /dev/null -d "csrf=$T" -d 'aksi=sandi' -d 'lama=siswaS-001' \
  -d 'baru=SandiPilihanSiswa99' -d 'ulang=SandiPilihanSiswa99' "$BASE/akun.php"
cek "sandi pilihan siswa tidak lagi ditandai permanen" \
  "$(sql "SELECT CASE WHEN sandi_info IS NULL THEN 'kosong' ELSE sandi_info END FROM users WHERE username = 'siswa1'")" "kosong"
OP4=/tmp/cbt_ku_op4.jar
masuk "$OP4" operator1 sandi12345
KARTU4=$(curl -s -b "$OP4" "$BASE/cetak_kartu_ujian.php")
cari "$KARTU4" "belum diketahui" "kartu menandai sandi yang sudah diganti sendiri (tidak dicetak)"

echo
echo "===== HASIL: $LULUS lulus, $GAGAL gagal ====="
[ "$GAGAL" -eq 0 ] || exit 1
