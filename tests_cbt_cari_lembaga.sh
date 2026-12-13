#!/usr/bin/env bash
# =====================================================================================
# Uji FITUR CARI NAMA LEMBAGA pada halaman "Tarik Data dari e-GURU" (v1.23.0).
#
# Permintaan pemilik: *"Pada yang saya tandai warna merah tambahkan fitur cari untuk
# mempercepat pencarian nama lembaga yang ingin di tarik datanya"* — kotak merah berada
# pada baris pil ringkasan (kanan).
#
# Yang diuji:
#   - kotak cari ada pada baris pil ringkasan, formulir GET biasa (bekerja tanpa JavaScript);
#   - penyaringan memakai SATU aturan `eguru_lembaga_saring()`: tidak peduli huruf besar/kecil,
#     setiap kata harus cocok (AND), nama lembaga & jenis ikut dicari;
#   - pil ringkasan tetap menghitung SELURUH lembaga (bukan hasil saring);
#   - "Menampilkan N dari M" + tautan Tampilkan semua/Reset saat tersaring;
#   - kata kunci tidak menemukan apa pun -> keadaan kosong (bukan tabel kosong), tanpa XSS;
#   - lembaga hasil saringan tetap dapat dibuka (pindah konteks sekolah);
#   - hak akses tidak berubah (operator/guru/siswa 403, tamu 302).
#
# Mode MANDIRI: menyiapkan salinan aplikasi + basis data CBT + basis data e-GURU kecil di /tmp
# (data aplikasi yang sebenarnya TIDAK disentuh).
#   bash tests_cbt_cari_lembaga.sh
# =====================================================================================
set -u
BASE="${1:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"
LULUS=0; GAGAL=0

SRV_PID=""
if [ -z "$BASE" ]; then
  PORT=""
  for _p in $(seq 8860 8910); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_cari_$$"
  EGDIR="/tmp/cbt_cari_eg_$$"
  rm -rf "$KERJA" "$EGDIR"; mkdir -p "$KERJA" "$EGDIR"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  EGDB="$EGDIR/eguru_uji.sqlite"
  EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_eguru_uji.php" >/dev/null
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
  EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" \
    > "/tmp/cbt_cari_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA" "$EGDIR"; }
  trap bersihkan EXIT
else
  DB="${CBT_DB:-$DIR/data/cbt.sqlite}"
  EGDB="${EGURU_DB:-}"
fi

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidakk(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }

# Kueri basis data e-GURU uji (dikirim lewat variabel lingkungan supaya kutip tunggal aman).
sqlE(){ DB="$EGDB" SQL="$1" php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:".getenv("DB")); $p->exec("PRAGMA foreign_keys=OFF"); $p->exec(getenv("SQL"));'; }

csrf(){
  local hal; hal=$(curl -s -b "$1" -c "$1" "$BASE/$2")
  printf '%s' "$hal" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//'
}
masuk(){
  rm -f "$1"
  local t; t=$(csrf "$1" login.php)
  curl -s -b "$1" -c "$1" -o /dev/null -d "csrf=$t" -d "username=$2" -d "password=$3" "$BASE/login.php"
}

echo "== 0. Versi & bentuk formulir pencarian =="
VER=$(grep -o "define('APP_VERSION', '[^']*'" "$DIR/inc/config.php" | sed "s/.*'\([^']*\)'$/\1/")
# Versi dibaca dari KODE (bukan angka mati): uji ini menuntut MINIMAL 1.23.0, sehingga kenaikan
# APP_VERSION pada fitur berikutnya tidak membuat uji ini gagal (aturan pemilik: setiap perbaikan
# menaikkan APP_VERSION).
VTERENDAH="1.23.0"
if [ -n "$VER" ] && [ "$(printf '%s\n%s\n' "$VER" "$VTERENDAH" | sort -V | head -1)" = "$VTERENDAH" ]; then
  ok "APP_VERSION minimal $VTERENDAH (dapat: $VER)"
else
  no "APP_VERSION minimal $VTERENDAH (dapat: ${VER:-kosong})"
fi
cari "$(cat "$DIR/tarik_eguru.php")" 'id="cariLembaga"' "kotak cari #cariLembaga ada di halaman Tarik Data"
cari "$(cat "$DIR/tarik_eguru.php")" 'name="cari"' "nama medan cari = cari (dapat dibagikan lewat URL)"
cari "$(cat "$DIR/tarik_eguru.php")" 'class="tarik-cari" method="get"' "formulir cari memakai GET (bekerja tanpa JavaScript)"
cari "$(cat "$DIR/inc/eguru.php")" 'function eguru_lembaga_saring' "aturan saring ada di satu penolong eguru_lembaga_saring()"
cari "$(cat "$DIR/assets/style.css")" '^\.tarik-alat{' "gaya baris pil + kotak cari ada di assets/style.css"

echo "== 1. Tambahan lembaga pada basis data e-GURU uji (nama seperti data nyata) =="
sqlE "INSERT INTO sekolah (id, nama, jenis, aktif, verifikasi) VALUES
  (91, 'MA Al-Islam Telaga Biru', 'madrasah', 1, 'disetujui'),
  (92, 'MA. Bahrul Ulum', 'madrasah', 1, 'disetujui'),
  (93, 'MA Muhammadiyah Boliyohuto', 'madrasah', 1, 'disetujui'),
  (94, 'MA Sirojuth Tholibiin Mootilango', 'madrasah', 1, 'disetujui'),
  (95, 'MAN 1 Kabupaten Gorontalo', 'umum', 1, 'disetujui')"
EG_JUMLAH=$(DB="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:".getenv("DB")); echo (int) $p->query("SELECT COUNT(*) FROM sekolah")->fetchColumn();')
cek "basis data e-GURU uji berisi 9 lembaga" "$EG_JUMLAH" "9"

SP=/tmp/cbt_cari_super.jar; OP=/tmp/cbt_cari_op.jar
rm -f /tmp/cbt_cari_*.jar
masuk "$SP" admin admin123
masuk "$OP" operator1 sandi12345

echo "== 2. Hak akses tidak berubah =="
cek "tanpa login dialihkan (302)" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/tarik_eguru.php?cari=uji")" "302"
cek "operator ditolak (403)" "$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/tarik_eguru.php?cari=uji")" "403"

echo "== 3. Tanpa kata kunci: seluruh lembaga tampil =="
PENUH=$(curl -s -b "$SP" -c "$SP" "$BASE/tarik_eguru.php")
cari "$PENUH" 'id="tblEguru"' "tabel lembaga tampil"
cari "$PENUH" "$EG_JUMLAH lembaga aktif di e-GURU" "pil ringkasan menyebut seluruh lembaga aktif ($EG_JUMLAH)"
while IFS= read -r _nm; do
  [ -n "$_nm" ] || continue
  cari "$PENUH" "$(printf '%s' "$_nm" | sed 's/[.[\*^$]/\\&/g')" "lembaga tampil: $_nm"
done <<< "$(DB="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:".getenv("DB"));
foreach($p->query("SELECT nama FROM sekolah ORDER BY id")->fetchAll(PDO::FETCH_COLUMN) as $v) echo $v, "\n";')"
tidakk "$PENUH" 'Menampilkan <b>' "tanpa kata kunci TIDAK ada baris hasil saringan"
tidakk "$PENUH" 'Tidak ada lembaga yang cocok' "tanpa kata kunci tidak muncul keadaan kosong"
tidakk "$PENUH" '>Reset<' "tautan Reset hanya muncul saat menyaring"
cek "kotak cari kosong tanpa kata kunci" \
  "$(printf '%s' "$PENUH" | grep -o 'id="cariLembaga" name="cari" value="[^"]*"' | head -1)" \
  'id="cariLembaga" name="cari" value=""'

echo "== 4. Menyaring dengan satu kata =="
S1=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=mootilango" "$BASE/tarik_eguru.php")
cari "$S1" 'MA Sirojuth Tholibiin Mootilango' "kata kunci 'mootilango' menemukan lembaganya"
tidakk "$S1" '<b>MA\. Bahrul Ulum</b>' "lembaga lain tidak ikut tampil"
tidakk "$S1" '<b>MA Muhammadiyah Boliyohuto</b>' "lembaga lain tidak ikut tampil (2)"
cari "$S1" '<b>1</b> dari' "baris hasil saringan: 1 dari N"
cari "$S1" "<b>$EG_JUMLAH</b> lembaga untuk kata kunci" "pembanding tetap jumlah SELURUH lembaga ($EG_JUMLAH)"
cari "$S1" 'Tampilkan semua lembaga' "tautan Tampilkan semua lembaga tersedia"
cari "$S1" '>Reset<' "tautan Reset tersedia saat menyaring"
cari "$S1" 'value="mootilango"' "kata kunci tetap terisi pada kotak cari"
cari "$S1" 'sekolah?eguru_pilih=94' "lembaga hasil saringan tetap dapat dibuatkan/dibuka"

echo "== 5. Tidak peduli huruf besar/kecil & sebagian nama =="
S2=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=MOOTILANGO" "$BASE/tarik_eguru.php")
cari "$S2" 'MA Sirojuth Tholibiin Mootilango' "kata kunci huruf besar tetap menemukan"
S3=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=bahrul" "$BASE/tarik_eguru.php")
cari "$S3" '<b>MA\. Bahrul Ulum</b>' "sebagian nama (bahrul) menemukan MA. Bahrul Ulum"
tidakk "$S3" '<b>MA Sirojuth Tholibiin Mootilango</b>' "lembaga lain tidak ikut tampil"
tidakk "$S3" '<b>MA Muhammadiyah Boliyohuto</b>' "lembaga lain tidak ikut tampil (2)"
S4=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=ma." "$BASE/tarik_eguru.php")
cari "$S4" 'MA\. Bahrul Ulum' "kata kunci bertanda titik tetap menemukan (ma.)"

echo "== 6. Beberapa kata: SEMUA kata harus cocok (AND) =="
S5=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=tholibiin mootilango" "$BASE/tarik_eguru.php")
cari "$S5" 'MA Sirojuth Tholibiin Mootilango' "dua kata menemukan lembaga yang memuat keduanya"
tidakk "$S5" '<b>MA\. Bahrul Ulum</b>' "lembaga yang hanya cocok sebagian tidak ikut"
S6=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=mootilango bahrul" "$BASE/tarik_eguru.php")
cari "$S6" 'Tidak ada lembaga yang cocok' "dua kata pada lembaga berbeda -> tidak ada hasil (AND)"
tidakk "$S6" 'id="tblEguru"' "tabel tidak dicetak saat tidak ada hasil (diganti keadaan kosong)"

echo "== 7. Kotak kosong -> kembali ke seluruh daftar =="
S7=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=   " "$BASE/tarik_eguru.php")
cari "$S7" 'id="tblEguru"' "kata kunci hanya spasi dianggap kosong (seluruh daftar)"
tidakk "$S7" 'Menampilkan <b>' "tidak ada baris hasil saringan untuk kata kunci kosong"

echo "== 8. Tidak ada hasil: keadaan kosong yang ramah + anti-XSS =="
S8=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=zzz tidak ada" "$BASE/tarik_eguru.php")
cari "$S8" 'Tidak ada lembaga yang cocok' "keadaan kosong dijelaskan"
cari "$S8" 'Tampilkan semua lembaga' "tombol kembali ke seluruh daftar tersedia pada keadaan kosong"
tidakk "$S8" 'id="tblEguru"' "tabel lembaga tidak dicetak saat kosong"
S9=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode 'cari=<script>alert(1)</script>' "$BASE/tarik_eguru.php")
cari "$S9" '&lt;script&gt;alert(1)&lt;/script&gt;' "kata kunci di-escape (anti-XSS)"
tidakk "$S9" '<script>alert(1)</script>' "tidak ada <script> mentah dari kata kunci"

echo "== 9. Pil ringkasan tetap menghitung SELURUH lembaga =="
HIT_SELURUH=$(printf '%s' "$PENUH" | grep -o 'lembaga aktif di e-GURU' | wc -l)
HIT_SARING=$(printf '%s' "$S1" | grep -o 'lembaga aktif di e-GURU' | wc -l)
cek "pil ringkasan tetap tampil saat menyaring" "$HIT_SARING" "$HIT_SELURUH"
cari "$S1" "$EG_JUMLAH lembaga aktif di e-GURU" "angka pil tidak berubah karena saringan"

echo "== 10. Membuka lembaga hasil saringan (pindah konteks sekolah) =="
S10=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=uji cbt" "$BASE/tarik_eguru.php")
cari "$S10" '<b>MA\. Uji CBT</b>' "lembaga berpasangan ditemukan lewat pencarian"
tidakk "$S10" '<b>MA Lembaga Uji Tanpa Isi</b>' "kata kunci dua kata tetap AND"
TAUTAN=$(printf '%s' "$S10" | grep -o 'tarik_eguru?sekolah=[0-9]*' | head -1)
cari "$TAUTAN" 'tarik_eguru?sekolah=' "tautan Buka pada hasil saringan ada"
SID=$(printf '%s' "$TAUTAN" | sed 's/.*=//')
if [ -n "$SID" ]; then
  cek "pindah konteks dari hasil saringan (302)" \
    "$(curl -s -b "$SP" -c "$SP" -o /dev/null -w '%{http_code}' "$BASE/tarik_eguru.php?sekolah=$SID")" "302"
  HAL_KONTEKS=$(curl -s -b "$SP" -c "$SP" "$BASE/tarik_eguru.php")
  cari "$HAL_KONTEKS" 'Lembaga cocok' "halaman penarikan data terbuka"
  cari "$HAL_KONTEKS" 'Tarik Data Sekarang' "tombol tarik data tersedia"
  curl -s -b "$SP" -c "$SP" -o /dev/null "$BASE/sekolah.php?keluar=1"
else
  no "tautan Buka pada hasil saringan tidak ditemukan"
fi

echo "== 11. Kerapian kode =="
cek "sintaks tarik_eguru.php" "$(php -l "$DIR/tarik_eguru.php" >/dev/null 2>&1 && echo baik || echo rusak)" "baik"
cek "sintaks inc/eguru.php" "$(php -l "$DIR/inc/eguru.php" >/dev/null 2>&1 && echo baik || echo rusak)" "baik"
tidakk "$(cat "$DIR/tarik_eguru.php")" 'href="/' "tidak ada tautan absolut (aplikasi disajikan pada subpath)"

echo
echo "== Ringkasan =="
echo "  LULUS: $LULUS   GAGAL: $GAGAL"
[ "$GAGAL" -eq 0 ] && echo "  SEMUA PEMERIKSAAN LULUS" || echo "  ADA PEMERIKSAAN YANG GAGAL"
[ "$GAGAL" -eq 0 ]
