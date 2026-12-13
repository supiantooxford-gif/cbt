#!/usr/bin/env bash
# =====================================================================================
# Uji PENYARINGAN AKTIVASI pada halaman "Tarik Data dari e-GURU" (v1.26.0).
#
# Permintaan pemilik (kotak merah pada kolom NAMA SEKOLAH/MADRASAH daftar Tarik Data):
# *"Lembaga yang masuk di daftar tarik data hanya sekolah yang statusnya aktif (sudah
# aktifasi) di e-Guru"*. Keputusan pemilik atas pertanyaan perencanaan:
#   1. SEMUA lembaga yang belum/tidak lagi aktivasi disembunyikan (termasuk yang sekolahnya
#      sudah ada di CBT);
#   2. jumlah lembaga yang disembunyikan DITAMPILKAN beserta penjelasan singkat.
#
# Yang diuji:
#   - daftar hanya memuat lembaga yang SUDAH AKTIVASI (permanen / aktif & belum berakhir);
#   - uji coba, masa aktif yang sudah berakhir, lembaga nonaktif, dan yang belum disetujui
#     di e-GURU TIDAK tampil;
#   - pil ringkasan & baris "Menampilkan N dari M" ikut daftar yang tersaring;
#   - keterangan jumlah lembaga yang disembunyikan + penjelasan singkat ada di halaman;
#   - pencarian (?cari=) hanya menyaring di dalam daftar yang aktif;
#   - aturan satu sumber: `eguru_sekolah_sudah_aktivasi()` / `eguru_sekolah_aktif_saja()`;
#   - basis data e-GURU LAMA (tanpa kolom `aktivasi`) tetap menampilkan seluruh lembaga;
#   - lembaga aktif tetap dapat dibuka dan datanya ditarik;
#   - hak akses, versi, sintaks, tanpa tautan absolut.
#
# Mode MANDIRI: menyiapkan salinan aplikasi + basis data CBT + basis data e-GURU kecil di /tmp
# (data aplikasi yang sebenarnya TIDAK disentuh).
#   bash tests_cbt_aktivasi_tarik.sh
# =====================================================================================
set -u
BASE="${1:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"
LULUS=0; GAGAL=0

SRV_PID=""
if [ -z "$BASE" ]; then
  PORT=""
  for _p in $(seq 9100 9160); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_aktif_$$"
  EGDIR="/tmp/cbt_aktif_eg_$$"
  rm -rf "$KERJA" "$EGDIR"; mkdir -p "$KERJA" "$EGDIR"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  EGDB="$EGDIR/eguru_uji.sqlite"
  EGDB_LAMA="$EGDIR/eguru_lama.sqlite"
  # Dua basis data e-GURU uji:
  #   • $EGDB      — e-GURU BARU: punya kolom `aktivasi` & `aktif_sampai` (keadaan hari ini)
  #   • $EGDB_LAMA — e-GURU LAMA: tanpa kedua kolom itu (perilaku lama harus tetap jalan)
  EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_eguru_uji.php" >/dev/null
  EGURU_DB_FILE="$EGDB_LAMA" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_eguru_uji.php" >/dev/null
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
  DB="$KERJA/data/cbt.sqlite"
  # Server UJI (salinan /tmp) — selalu memakai basis data e-GURU uji yang punya kolom aktivasi.
  EGURU_DB_FILE="$EGDB" CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite \
    -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_aktif_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA" "$EGDIR"; }
  trap bersihkan EXIT
else
  DB="${CBT_DB:-$DIR/data/cbt.sqlite}"
  EGDB="${EGURU_DB:-}"
  EGDB_LAMA="${EGURU_DB_LAMA:-}"
  KERJA="$DIR"
fi

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidakk(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }

# Kueri basis data e-GURU uji.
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

echo "== 0. Versi & aturan satu sumber ada di inc/eguru.php =="
VER=$(grep -o "define('APP_VERSION', '[^']*'" "$DIR/inc/config.php" | sed "s/.*'\([^']*\)'$/\1/")
# Versi dibaca dari KODE, hanya menuntut MINIMAL versi fitur ini (aturan pemilik: setiap
# perbaikan menaikkan APP_VERSION, jadi angka mati akan membuat uji ini gagal di kemudian hari).
VTERENDAH="1.26.0"
if [ -n "$VER" ] && [ "$(printf '%s\n%s\n' "$VER" "$VTERENDAH" | sort -V | head -1)" = "$VTERENDAH" ]; then
  ok "APP_VERSION minimal $VTERENDAH (dapat: $VER)"
else
  no "APP_VERSION minimal $VTERENDAH (dapat: ${VER:-kosong})"
fi
cari "$(cat "$DIR/inc/eguru.php")" 'function eguru_sekolah_sudah_aktivasi' \
  "aturan 'sudah aktivasi' ada pada satu penolong eguru_sekolah_sudah_aktivasi()"
cari "$(cat "$DIR/inc/eguru.php")" 'function eguru_sekolah_aktif_saja' \
  "penyaring daftar ada pada satu penolong eguru_sekolah_aktif_saja()"
cari "$(cat "$DIR/inc/eguru.php")" 'function eguru_kolom_aktivasi' \
  "e-GURU lama (tanpa kolom aktivasi) dikenali lewat eguru_kolom_aktivasi()"
cari "$(cat "$DIR/tarik_eguru.php")" 'eguru_sekolah_aktif_saja(\$egSemua)' \
  "halaman Tarik Data memakai penolong itu (tidak menyaring sendiri)"
tidakk "$(cat "$DIR/tarik_eguru.php")" "aktivasi = '" \
  "halaman tidak menulis aturan aktivasi sendiri (hanya memanggil penolong)"
cari "$(cat "$DIR/tarik_eguru.php")" 'id="ketAktivasiLembaga"' \
  "keterangan jumlah lembaga yang disembunyikan ada di halaman"

echo "== 1. Menyiapkan status aktivasi pada basis data e-GURU uji =="
# e-GURU BARU: tambahkan kolom aktivasi (meniru skema e-GURU sekarang).
sqlE "ALTER TABLE sekolah ADD COLUMN aktivasi TEXT;
      ALTER TABLE sekolah ADD COLUMN aktif_sampai TEXT;
      UPDATE sekolah SET aktivasi='aktif',    aktif_sampai=date('now','+300 day') WHERE id=1;
      UPDATE sekolah SET aktivasi='uji_coba', aktif_sampai=NULL                  WHERE id=2;
      UPDATE sekolah SET aktivasi='permanen', aktif_sampai=NULL                  WHERE id=3;
      UPDATE sekolah SET aktivasi='aktif',    aktif_sampai=date('now','-10 day')  WHERE id=4;
      INSERT INTO sekolah (id, nama, jenis, aktif, verifikasi, aktivasi, aktif_sampai)
        VALUES (5, 'MA Nonaktif Uji', 'madrasah', 0, 'disetujui', 'aktif', date('now','+300 day'));
      INSERT INTO sekolah (id, nama, jenis, aktif, verifikasi, aktivasi, aktif_sampai)
        VALUES (6, 'MA Belum Disetujui Uji', 'madrasah', 1, 'menunggu', 'aktif', date('now','+300 day'));"
EG_JUMLAH=$(DB="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:".getenv("DB")); echo (int) $p->query("SELECT COUNT(*) FROM sekolah")->fetchColumn();')
cek "basis data e-GURU uji berisi 6 lembaga" "$EG_JUMLAH" "6"
# ⚠️ Nilai teks WAJIB kutip TUNGGAL: `aktivasi="aktif"` dibaca SQLite sebagai NAMA KOLOM `aktif`
# (kolom itu ADA) sehingga hasilnya salah tanpa galat — pelajaran dari uji ini sendiri.
AKTIF_SQL=$(DB="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:".getenv("DB"));
$sql = "SELECT COUNT(*) FROM sekolah WHERE aktif = 1 AND verifikasi = ? "
     . "AND (aktivasi = ? OR (aktivasi = ? AND date(aktif_sampai) >= date(?)))";
$st = $p->prepare($sql);
$st->execute(["disetujui", "permanen", "aktif", date("Y-m-d")]);
echo (int) $st->fetchColumn();')
cek "yang SUDAH aktivasi (harap 2: MA. Uji CBT + MA Lembaga Uji Tanpa Isi)" "$AKTIF_SQL" "2"

SP=/tmp/cbt_aktif_super.jar; OP=/tmp/cbt_aktif_op.jar
rm -f /tmp/cbt_aktif_*.jar
masuk "$SP" admin admin123
masuk "$OP" operator1 sandi12345

echo "== 2. Hak akses tidak berubah =="
cek "tanpa login dialihkan (302)" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/tarik_eguru.php")" "302"
cek "operator ditolak (403)" "$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/tarik_eguru.php")" "403"

echo "== 3. Daftar hanya memuat lembaga yang SUDAH AKTIVASI =="
HAL=$(curl -s -b "$SP" -c "$SP" "$BASE/tarik_eguru.php")
cari "$HAL" 'id="tblEguru"' "tabel lembaga tampil"
cari "$HAL" '<b>MA\. Uji CBT</b>' "lembaga berstatus aktif (masa aktif berjalan) tampil"
cari "$HAL" '<b>MA Lembaga Uji Tanpa Isi</b>' "lembaga PERMANEN tampil (bukan hanya 'aktif')"
tidakk "$HAL" 'MTsS Lain Yang Tak Terpakai' "lembaga masa UJI COBA tidak tampil"
tidakk "$HAL" 'MA Formulir Saran Uji' "lembaga yang masa aktifnya sudah BERAKHIR tidak tampil"
tidakk "$HAL" 'MA Nonaktif Uji' "lembaga NONAKTIF di e-GURU tidak tampil"
tidakk "$HAL" 'MA Belum Disetujui Uji' "lembaga yang BELUM DISETUJUI di e-GURU tidak tampil"
cek "hanya 2 tombol aksi (2 lembaga tampil)" \
  "$(printf '%s' "$HAL" | grep -o 'tarik_eguru?sekolah=[0-9]*\|sekolah?eguru_pilih=[0-9]*' | wc -l)" "2"

echo "== 4. Pil ringkasan & keterangan jumlah yang disembunyikan =="
cari "$HAL" '2 lembaga aktif di e-GURU' "pil ringkasan menghitung lembaga AKTIF saja (2)"
tidakk "$HAL" "$EG_JUMLAH lembaga aktif di e-GURU" "pil TIDAK memakai jumlah seluruh lembaga"
cari "$HAL" '<b>4</b> lembaga disembunyikan' "jumlah lembaga yang disembunyikan disebut (4)"
cari "$HAL" 'hanya memuat lembaga yang sudah melakukan aktivasi' "penjelasan singkat alasannya ada"
cari "$HAL" 'masa uji coba, masa aktifnya sudah berakhir, atau dinonaktifkan' \
  "penjelasan menyebut sebab-sebabnya"
cari "$HAL" 'muncul sendiri di sini setelah melakukan aktivasi' \
  "penjelasan memberi tahu kapan lembaga akan muncul"
cari "$(cat "$DIR/assets/style.css")" '^\.tarik-aktivasi{' "gaya kotak keterangan ada di assets/style.css"

echo "== 5. Pencarian hanya di dalam daftar yang aktif =="
S1=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=uji cbt" "$BASE/tarik_eguru.php")
cari "$S1" '<b>MA\. Uji CBT</b>' "pencarian menemukan lembaga aktif"
cari "$S1" '<b>1</b> dari' "baris hasil saringan memakai pembanding lembaga AKTIF (1 dari 2)"
cari "$S1" '<b>2</b> lembaga untuk kata kunci' "pembanding saringan = jumlah lembaga aktif"
S2=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=formulir" "$BASE/tarik_eguru.php")
cari "$S2" 'Tidak ada lembaga yang cocok' "lembaga tak aktif TIDAK dapat ditemukan lewat pencarian"
tidakk "$S2" 'MA Formulir Saran Uji' "nama lembaga tak aktif tidak bocor lewat pencarian"
S3=$(curl -s -b "$SP" -c "$SP" --get --data-urlencode "cari=nonaktif" "$BASE/tarik_eguru.php")
cari "$S3" 'Tidak ada lembaga yang cocok' "lembaga nonaktif juga tidak dapat ditemukan"

echo "== 6. Aturan penolong diuji langsung (permanen/aktif/habis/uji coba/nonaktif) =="
HASIL=$(EGURU_DB_FILE="$EGDB" CBT_DB_FILE="$DB" KERJA="$KERJA" php -d extension=pdo -d extension=pdo_sqlite -r '
require getenv("KERJA") . "/inc/init.php";
require getenv("KERJA") . "/inc/eguru.php";
$dasar = ["id" => 1, "nama" => "X", "jenis" => "madrasah", "aktif" => 1, "verifikasi" => "disetujui"];
$kasus = [
  ["permanen tanpa tanggal", ["aktivasi" => "permanen", "aktif_sampai" => null], true],
  ["aktif belum berakhir",   ["aktivasi" => "aktif", "aktif_sampai" => date("Y-m-d", strtotime("+30 day"))], true],
  ["aktif batas HARI INI",   ["aktivasi" => "aktif", "aktif_sampai" => date("Y-m-d")], true],
  ["aktif sudah berakhir",   ["aktivasi" => "aktif", "aktif_sampai" => date("Y-m-d", strtotime("-1 day"))], false],
  ["uji coba",               ["aktivasi" => "uji_coba", "aktif_sampai" => null], false],
  ["nilai rusak + tanggal",  ["aktivasi" => "1", "aktif_sampai" => date("Y-m-d", strtotime("+5 day"))], true],
  ["nilai rusak tanpa tgl",  ["aktivasi" => "1", "aktif_sampai" => null], true],
  ["lembaga dinonaktifkan",  ["aktivasi" => "aktif", "aktif_sampai" => null, "aktif" => 0], false],
  ["belum disetujui",        ["aktivasi" => "aktif", "aktif_sampai" => null, "verifikasi" => "menunggu"], false],
];
foreach ($kasus as $k) {
  $r = array_merge($dasar, $k[1]);
  echo (eguru_sekolah_sudah_aktivasi($r) === $k[2] ? "ok" : "SALAH"), "|", $k[0], "\n";
}
$semua = eguru_sekolah_lengkap();
$aktif = eguru_sekolah_aktif_saja($semua);
echo "jumlah|", count($semua), "|", count($aktif), "\n";
echo "tampil|", implode(",", array_map(fn(array $r): string => (string) $r["nama"], $aktif)), "\n";
')
if printf '%s' "$HASIL" | grep -q '^SALAH|'; then
  no "aturan aktivasi penolong (lihat: $(printf '%s' "$HASIL" | grep '^SALAH|'))"
else
  ok "penolong: permanen / aktif berjalan / batas hari ini / habis / uji coba / nilai rusak / nonaktif / belum disetujui"
fi
cari "$HASIL" '^jumlah|6|2$' "eguru_sekolah_lengkap 6 lembaga -> eguru_sekolah_aktif_saja 2 lembaga"
cari "$HASIL" '^tampil|MA Lembaga Uji Tanpa Isi,MA\. Uji CBT$' "sisa lembaga aktif & urutannya tetap"

echo "== 7. Basis data e-GURU LAMA (tanpa kolom aktivasi) tetap menampilkan semua =="
LAMA=$(EGURU_DB_FILE="$EGDB_LAMA" CBT_DB_FILE="$DB" KERJA="$KERJA" php -d extension=pdo -d extension=pdo_sqlite -r '
require getenv("KERJA") . "/inc/init.php";
require getenv("KERJA") . "/inc/eguru.php";
echo "kolom|", eguru_kolom_aktivasi() ? "ada" : "tidak", "\n";
$semua = eguru_sekolah_lengkap();
$aktif = eguru_sekolah_aktif_saja($semua);
echo "jumlah|", count($semua), "|", count($aktif), "\n";
')
cari "$LAMA" '^kolom|tidak$' "e-GURU lama dikenali (kolom aktivasi tidak ada)"
cari "$LAMA" '^jumlah|4|4$' "e-GURU lama: SELURUH lembaga tetap tampil (perilaku lama)"
cari "$(cat "$DIR/tarik_eguru.php")" 'if (eguru_kolom_aktivasi())' \
  "halaman tidak mencetak kotak keterangan bila kolom aktivasi belum ada"

echo "== 8. Lembaga aktif tetap dapat dibuka & datanya ditarik =="
SID=$(printf '%s' "$HAL" | grep -o 'tarik_eguru?sekolah=[0-9]*' | head -1 | sed 's/.*=//')
if [ -n "$SID" ]; then
  cek "pindah konteks sekolah (302)" \
    "$(curl -s -b "$SP" -c "$SP" -o /dev/null -w '%{http_code}' "$BASE/tarik_eguru.php?sekolah=$SID")" "302"
  KONTEKS=$(curl -s -b "$SP" -c "$SP" "$BASE/tarik_eguru.php")
  cari "$KONTEKS" 'Tarik Data Sekarang' "tombol Tarik Data tersedia untuk lembaga aktif"
  T=$(printf '%s' "$KONTEKS" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
  cek "menarik data lembaga aktif (302)" \
    "$(curl -s -b "$SP" -c "$SP" -o /dev/null -w '%{http_code}' -d "csrf=$T" "$BASE/tarik_eguru.php")" "302"
  KONTEKS2=$(curl -s -b "$SP" -c "$SP" "$BASE/tarik_eguru.php")
  cari "$KONTEKS2" 'Hasil Penarikan Data' "penarikan data lembaga aktif berhasil"
  curl -s -b "$SP" -c "$SP" -o /dev/null "$BASE/sekolah.php?keluar=1"
else
  no "tautan Buka lembaga aktif tidak ditemukan"
fi

echo "== 9. Kerapian kode & aset =="
cek "sintaks tarik_eguru.php" "$(php -l "$DIR/tarik_eguru.php" >/dev/null 2>&1 && echo baik || echo rusak)" "baik"
cek "sintaks inc/eguru.php" "$(php -l "$DIR/inc/eguru.php" >/dev/null 2>&1 && echo baik || echo rusak)" "baik"
tidakk "$(cat "$DIR/tarik_eguru.php")" 'href="/' "tidak ada tautan absolut (aplikasi disajikan pada subpath)"
cari "$HAL" "assets/style.css?v=$VER" "versi aset CSS mengikuti APP_VERSION"

echo
echo "== Ringkasan =="
echo "  LULUS: $LULUS   GAGAL: $GAGAL"
if [ "$GAGAL" -eq 0 ]; then echo "  SEMUA PEMERIKSAAN LULUS"; else echo "  ADA PEMERIKSAAN YANG GAGAL"; fi
[ "$GAGAL" -eq 0 ]
