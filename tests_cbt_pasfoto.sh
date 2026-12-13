#!/usr/bin/env bash
# =====================================================================================
# Uji PAS FOTO SISWA DARI e-GURU pada Kartu Peserta Ujian — CBT v1.38.0 (skema tetap v11)
#
# Permintaan pemilik: *"Pada yang ditandai warna merah tambahkan fitur tambahkan pas foto.
# Pas foto diambil dari pas foto siswa yang diunggah di akun e-Guru masing-masing lembaga."*
#
# Yang diuji:
#   A. Penarikan data dari e-GURU IKUT menyalin pas foto siswa (siswa.foto).
#   B. Tombol "Ambil Pas Foto dari e-GURU" pada bilah atas lembar Kartu Peserta Ujian
#      (POST + CSRF, hanya operator/Super Admin dalam konteks sekolah).
#   C. Foto benar-benar muncul pada kartu (<img>), siswa tanpa foto tetap huruf awal nama.
#   D. Foto e-GURU kosong TIDAK mengosongkan foto CBT (tidak ada operasi destruktif).
#   E. Basis data e-GURU tidak pernah ditulis (md5 sama sebelum & sesudah).
#   F. Pesan yang jelas saat lembaga belum ada di e-GURU / saat tidak ada foto baru.
#
# Mode MANDIRI: salinan aplikasi + basis data CBT + basis data e-GURU kecil di /tmp
# (data aplikasi yang sebenarnya tidak pernah disentuh).
#   bash tests_cbt_pasfoto.sh
# =====================================================================================
set -u
BASE="${1:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"
LULUS=0; GAGAL=0

SRV_PID=""
if [ -z "$BASE" ]; then
  PORT=""
  for _p in $(seq 8750 8799); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_pf_$$"
  EGDIR="/tmp/cbt_pf_eguru_$$"
  rm -rf "$KERJA" "$EGDIR"; mkdir -p "$KERJA" "$EGDIR"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  EGDB="$EGDIR/eguru_uji.sqlite"
  EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_eguru_uji.php" >/dev/null
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
  EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" \
    > "/tmp/cbt_pf_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  APP="$KERJA"
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA" "$EGDIR"; }
  trap bersihkan EXIT
else
  DB="${CBT_DB:-$DIR/data/cbt.sqlite}"
  EGDB="${EGURU_DB:-}"
  APP="$DIR"
fi

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidakk(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }

sqlx(){ DB="$1" SQL="$2" php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:".getenv("DB")); $q=$p->query(getenv("SQL")); echo ($q?$q->fetchColumn():"0");'; }
sql(){ sqlx "$DB" "$1"; }
sqlE(){ sqlx "$EGDB" "$1"; }
sqlw(){ DB="$1" SQL="$2" php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:".getenv("DB")); $p->exec("PRAGMA foreign_keys=OFF"); $p->exec(getenv("SQL"));'; }
isi(){ sqlw "$DB" "$1"; }
isiE(){ sqlw "$EGDB" "$1"; }

csrf(){
  local hal; hal=$(curl -s -b "$1" -c "$1" "$BASE/$2")
  local t; t=$(printf '%s' "$hal" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
  printf '%s' "$t"
}
masuk(){
  rm -f "$1"
  local t; t=$(csrf "$1" login.php)
  curl -s -b "$1" -c "$1" -o /dev/null -d "csrf=$t" -d "username=$2" -d "password=$3" "$BASE/login.php"
}

FOTO1='https://media.vibecoder.co.id/app-media/uji/pasfoto-rizki.jpg'
FOTO2='https://media.vibecoder.co.id/app-media/uji/pasfoto-aisyah.jpg'
SP=/tmp/cbt_pf_super.jar; OP=/tmp/cbt_pf_op.jar; GR=/tmp/cbt_pf_guru.jar; SW=/tmp/cbt_pf_siswa.jar
rm -f /tmp/cbt_pf_*.jar

echo "=== A. PAS FOTO PADA e-GURU (sumber tunggal) ==="
cek "fixture: siswa e-GURU S-001 ada" "$(sqlE "SELECT COUNT(*) FROM siswa WHERE nis = 'S-001'")" "1"
cek "fixture: belum ada foto di e-GURU" "$(sqlE "SELECT COUNT(*) FROM siswa WHERE foto IS NOT NULL AND TRIM(foto) <> ''")" "0"
cek "CBT: semua siswa belum punya pas foto" "$(sql "SELECT COUNT(*) FROM siswa WHERE foto IS NOT NULL AND TRIM(foto) <> ''")" "0"
# Pas foto diunggah di akun e-GURU lembaga (Data Siswa) — di sini disimulasikan pada salinan uji.
isiE "UPDATE siswa SET foto = '$FOTO1' WHERE nis = 'S-001'"
isiE "UPDATE siswa SET foto = '$FOTO2' WHERE nis = '2401001'"
cek "dua siswa e-GURU berpas foto" "$(sqlE "SELECT COUNT(*) FROM siswa WHERE foto IS NOT NULL AND TRIM(foto) <> ''")" "2"

echo "=== B. TARIK DATA e-GURU ikut menyalin pas foto ==="
masuk "$SP" admin admin123
MD5_EG_AWAL=$(md5sum "$EGDB" | cut -d' ' -f1)
curl -s -b "$SP" -c "$SP" -o /dev/null "$BASE/tarik_eguru.php?sekolah=1"
T=$(csrf "$SP" tarik_eguru.php)
cek "POST tarik data (302)" "$(curl -s -b "$SP" -c "$SP" -o /dev/null -w '%{http_code}' -d "csrf=$T" "$BASE/tarik_eguru.php")" "302"
HASIL=$(curl -s -b "$SP" -c "$SP" "$BASE/tarik_eguru.php")
cari "$HASIL" 'pas foto siswa' "pesan hasil penarikan menyebut pas foto siswa"
cek "pas foto siswa S-001 tersalin dari e-GURU" "$(sql "SELECT foto FROM siswa WHERE nis = 'S-001'")" "$FOTO1"
cek "pas foto siswa 2401001 tersalin dari e-GURU" "$(sql "SELECT foto FROM siswa WHERE nis = '2401001'")" "$FOTO2"
cek "siswa lain (S-002) tetap tanpa foto" "$(sql "SELECT COUNT(*) FROM siswa WHERE nis = 'S-002' AND (foto IS NULL OR TRIM(foto) = '')")" "1"
cek "md5 basis data e-GURU tidak berubah (baca-saja)" "$(md5sum "$EGDB" | cut -d' ' -f1)" "$MD5_EG_AWAL"

echo "=== C. Siapkan sandi siswa (syarat membuka lembar kartu) ==="
masuk "$OP" operator1 sandi12345
masuk "$GR" ahmad RahasiaAhmad1   # setelah tarik, akun guru = akun e-GURU
masuk "$SW" siswa1 siswa123
T=$(csrf "$OP" siswa.php)
curl -s -L -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d 'aksi=sandi_siap' -d 'mode=acak' \
  -d 'lingkup=semua' -d 'konfirmasi=SETUJUI' "$BASE/siswa.php"
# foto dikosongkan lagi pada salinan supaya TOMBOL (bukan penarikan) yang diuji
isi "UPDATE siswa SET foto = NULL"
cek "foto CBT dikosongkan untuk uji tombol" "$(sql "SELECT COUNT(*) FROM siswa WHERE foto IS NOT NULL AND TRIM(foto) <> ''")" "0"

echo "=== D. Tombol pada bilah atas lembar Kartu Peserta Ujian ==="
H=$(curl -s -b "$OP" -o /tmp/cbt_pf_kartu.html -w '%{http_code}' "$BASE/cetak_kartu_ujian.php")
cek "halaman kartu ujian (200)" "$H" "200"
KARTU=$(cat /tmp/cbt_pf_kartu.html)
cari "$KARTU" 'id="btnPasFoto"' "tombol pas foto ada di bilah atas (kotak merah pemilik)"
cari "$KARTU" 'Ambil Pas Foto dari e-GURU' "label tombol menjelaskan sumber foto (e-GURU)"
cari "$KARTU" 'name="aksi" value="foto"' "tombol mengirim aksi=foto"
cari "$KARTU" 'name="csrf"' "formulir tombol memakai token CSRF"
tidakk "$KARTU" 'href="/' "tidak ada tautan absolut (aman pada subpath /cbt/)"
cari "$KARTU" 'Pas foto: <b>0</b> kartu memakai pas foto siswa dari e-GURU' "keterangan jumlah kartu berfoto tampil"
cari "$KARTU" 'masih memakai huruf awal nama' "keterangan siswa yang belum berfoto tampil"
cari "$KARTU" 'ku-foto-awal' "kartu tanpa foto memakai huruf awal nama"
cari "$KARTU" 'ku-info-cetak,.ku-notice{display:none' "kotak pemberitahuan TIDAK ikut tercetak"

echo "=== E. Hak akses & CSRF ==="
cek "guru tidak boleh menekan tombol (403)" \
  "$(curl -s -b "$GR" -o /dev/null -w '%{http_code}' -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php")" "403"
cek "siswa tidak boleh menekan tombol (403)" \
  "$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php")" "403"
cek "tamu dialihkan (302)" \
  "$(curl -s -o /dev/null -w '%{http_code}' -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php")" "302"
cek "POST tanpa CSRF ditolak (419)" \
  "$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php")" "419"
cek "belum ada foto yang masuk sebelum tombol ditekan" \
  "$(sql "SELECT COUNT(*) FROM siswa WHERE foto IS NOT NULL AND TRIM(foto) <> ''")" "0"

echo "=== F. Tekan tombol: pas foto ditarik dari e-GURU ==="
T=$(csrf "$OP" cetak_kartu_ujian.php)
REDIR=$(curl -s -b "$OP" -c "$OP" -o /dev/null -w '%{http_code} %{redirect_url}' \
  -d "csrf=$T" -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php?kelas=0&cari=")
cari "$REDIR" "302" "POST tombol dialihkan kembali ke lembar kartu (302)"
cari "$REDIR" "cetak_kartu_ujian" "pengalihan menuju lembar kartu ujian"
cek "foto Rizki (S-001) terisi dari e-GURU" "$(sql "SELECT foto FROM siswa WHERE nis = 'S-001'")" "$FOTO1"
cek "foto siswa 2401001 terisi dari e-GURU" "$(sql "SELECT foto FROM siswa WHERE nis = '2401001'")" "$FOTO2"
cek "siswa tanpa foto di e-GURU tidak diberi foto" \
  "$(sql "SELECT COUNT(*) FROM siswa WHERE nis = 'S-002' AND (foto IS NULL OR TRIM(foto) = '')")" "1"
KARTU2=$(curl -s -b "$OP" -c "$OP" "$BASE/cetak_kartu_ujian.php")
cari "$KARTU2" 'id="notifPasFoto"' "pemberitahuan hasil tampil pada lembar kartu"
cari "$KARTU2" '2 pas foto siswa diperbarui dari e-GURU' "pesan menyebut jumlah foto yang diperbarui"
cari "$KARTU2" 'ku-notice-ok' "pemberitahuan sukses bergaya hijau (ok)"
cari "$KARTU2" "$FOTO1" "URL pas foto tercetak pada kartu siswa (tag img)"
cari "$KARTU2" 'alt="Foto Rizki Pratama"' "gambar foto memakai keterangan alt nama siswa"
cari "$KARTU2" 'Pas foto: <b>2</b> kartu' "keterangan jumlah kartu berfoto ikut diperbarui"
JML_IMG=$(printf '%s' "$KARTU2" | grep -o 'app-media/uji/pasfoto-' | wc -l)
cek "jumlah kotak foto berisi gambar (bukan huruf awal nama)" "$JML_IMG" "2"
JML_AWAL=$(printf '%s' "$KARTU2" | grep -o 'class="ku-foto-awal"' | wc -l)
cek "sisanya tetap memakai huruf awal nama" "$JML_AWAL" "2"

echo "=== G. Tekan lagi: tidak ada foto baru (pesan menjelaskan) ==="
T=$(csrf "$OP" cetak_kartu_ujian.php)
curl -s -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php"
KARTU3=$(curl -s -b "$OP" -c "$OP" "$BASE/cetak_kartu_ujian.php")
cari "$KARTU3" 'Tidak ada pas foto baru' "pesan 'tidak ada pas foto baru' muncul (bukan diam)"
cari "$KARTU3" 'sudah sama dengan data CBT' "pesan menjelaskan foto sudah sama dengan data CBT"
cari "$KARTU3" 'ku-notice-warn' "pemberitahuan 'tidak ada foto baru' bergaya peringatan"
cari "$KARTU3" 'diunggah pada akun e-GURU' "pesan menunjukkan di mana pas foto diunggah"
cek "foto tidak berubah setelah ditekan ulang" "$(sql "SELECT foto FROM siswa WHERE nis = 'S-001'")" "$FOTO1"

echo "=== H. Saringan kelas dipertahankan setelah menekan tombol ==="
KELAS_ID=$(sql "SELECT id FROM kelas WHERE nama = 'VII-A' AND sekolah_id = 1")
T=$(csrf "$OP" cetak_kartu_ujian.php)
REDIR2=$(curl -s -b "$OP" -c "$OP" -o /dev/null -w '%{redirect_url}' \
  -d "csrf=$T" -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php?kelas=$KELAS_ID")
cari "$REDIR2" "kelas=$KELAS_ID" "saringan kelas ikut dibawa pada pengalihan"

echo "=== I. Foto e-GURU yang kosong tidak mengosongkan foto CBT ==="
isi "UPDATE siswa SET foto = '$FOTO2' WHERE nis = 'S-002'"
T=$(csrf "$OP" cetak_kartu_ujian.php)
curl -s -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d 'aksi=foto' "$BASE/cetak_kartu_ujian.php"
cek "foto CBT siswa tanpa foto e-GURU tetap utuh" "$(sql "SELECT foto FROM siswa WHERE nis = 'S-002'")" "$FOTO2"
isi "UPDATE siswa SET foto = NULL WHERE nis = 'S-002'"

echo "=== J. Aturan satu tempat: eguru_pasfoto_tarik() & eguru_pasfoto_url() ==="
OUT=$(CBT_DB_FILE="$DB" EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$APP"'/inc/init.php";
require_once "'"$APP"'/inc/eguru.php";
$h = eguru_pasfoto_tarik(1);
echo ($h["ok"] ? "ok" : "gagal") . "|" . $h["foto_eguru"] . "|" . $h["sama"] . "|" . $h["lembaga"] . "|"
   . (eguru_pasfoto_url("javascript:alert(1)") === null ? "tolak" : "lolos") . "|"
   . (eguru_pasfoto_url("  ") === null ? "tolos" : "lolos") . "|"
   . (eguru_pasfoto_url("https://contoh.id/a.jpg") !== null ? "terima" : "buang");')
cek "fungsi sinkron: ok + 2 foto e-GURU + 2 sudah sama + lembaga dikenali + penyaring URL" \
  "$OUT" "ok|2|2|MA. Uji CBT|tolak|tolos|terima"
OUT2=$(CBT_DB_FILE="$DB" EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$APP"'/inc/init.php";
require_once "'"$APP"'/inc/eguru.php";
q("INSERT INTO sekolah (nama, jenjang, verifikasi, aktif, tahun_ajaran, semester, kkm, aktivasi, dibuat)
   VALUES (?,?,?,?,?,?,?,?,?)", ["SMP Bukan e-GURU", "SMP/MTs", "disetujui", 1, "2025/2026", "Ganjil", 75, "permanen", "2026-01-01 00:00:00"]);
$id = (int) db()->lastInsertId();
$h = eguru_pasfoto_tarik($id);
echo ($h["ok"] ? "ok" : "gagal") . "|" . (str_contains($h["galat"], "belum ada di aplikasi e-GURU") ? "jelas" : $h["galat"]);')
cek "lembaga tanpa pasangan di e-GURU: galat dijelaskan" "$OUT2" "gagal|jelas"

echo "=== K. Basis data e-GURU tetap tidak tersentuh sampai akhir ==="
cek "md5 basis data e-GURU (akhir)" "$(md5sum "$EGDB" | cut -d' ' -f1)" "$MD5_EG_AWAL"
cek "tidak ada berkas gambar yang disimpan CBT" "$(ls "$APP/data" | grep -ci '\.jpg\|\.png' || true)" "0"

echo
echo "---------------------------------------------"
echo "LULUS: $LULUS   GAGAL: $GAGAL"
[ "$GAGAL" -eq 0 ] || exit 1
