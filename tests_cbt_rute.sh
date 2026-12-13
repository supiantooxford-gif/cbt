#!/usr/bin/env bash
# ============================================================================
# Uji ALAMAT RAPI CBT (v1.37.0) — `.php` tidak lagi terlihat pada alamat halaman.
#
# Permintaan pemilik: *"Apakah bisa semua alamat .php di sembunyikan agar terlihat profesional?
# seperti aplikasi supervisi atau e-guru yang tidak muncul"*.
#
# Yang diuji:
#   1. alamat rapi (`…/cbt/login`, `…/cbt/ujian`) melayani halaman yang SAMA dengan alamat `.php`-nya,
#      termasuk pengiriman FORMULIR (POST) dan kueri (`?id=1`);
#   2. TIDAK ada tautan/formulir internal berakhiran `.php` pada halaman mana pun (halaman masuk,
#      dasbor, formulir, lembar cetak, potongan `pantau_ujian`);
#   3. alamat lama (`…/ujian.php`) tetap bekerja TANPA pengalihan — tautan lama tidak rusak;
#   4. `…/index` → akar aplikasi (301) dan `…/ujian/` → `…/ujian` (301, kueri dipertahankan);
#   5. menu sidebar yang aktif tetap benar (memakai `basename($_SERVER['SCRIPT_NAME'])`);
#   6. berkas biner (`.docx` bank soal, CSV template) & JSON tidak rusak oleh penyaring keluaran;
#   7. jalur tak dikenal tetap berperilaku seperti sebelumnya (bukan 404 — server produksi juga
#      menyerahkannya ke `index.php`).
#
# Semua pengujian berjalan pada SALINAN aplikasi di /tmp — data asli tidak disentuh.
#   Jalankan dari folder aplikasi:  bash tests_cbt_rute.sh
# ============================================================================
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
WS="$(cd "$DIR/.." && pwd)"
APP="$DIR"
ROUTER="$WS/cbt_router.php"      # router TIRUAN perilaku Caddy (bukan bagian aplikasi)
PORT=${CBT_RUTE_PORT:-$(( 20000 + (RANDOM % 2000) ))}
TMP="$(mktemp -d /tmp/cbt-rute-XXXXXX)"
PUB="$TMP/pub"
URL="http://127.0.0.1:$PORT/cbt"
PHP="php -d extension=pdo -d extension=pdo_sqlite"
# Versi aplikasi dibaca dari KODE (jangan angka mati — setiap perbaikan wajib menaikkan
# APP_VERSION, sehingga angka mati membuat uji ini gagal tanpa ada yang rusak).
VER_APP=$(grep -o "define('APP_VERSION', '[^']*')" "$DIR/inc/config.php" | head -1 | sed "s/.*'\\([^']*\\)')/\\1/")

PASS=0
FAIL=0

cek() { # nama, harapan, dapat
  if [ "$2" = "$3" ]; then
    PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"
  else
    FAIL=$((FAIL + 1)); printf '  GAGAL %s (harap: %s | dapat: %s)\n' "$1" "$2" "$3"
  fi
}
cekada() { # nama, pola, berkas
  if grep -qF -- "$2" "$3" 2>/dev/null; then
    PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"
  else
    FAIL=$((FAIL + 1)); printf '  GAGAL %s (tidak menemukan: %s)\n' "$1" "$2"
  fi
}
cektidak() { # nama, pola, berkas
  if grep -qF -- "$2" "$3" 2>/dev/null; then
    FAIL=$((FAIL + 1)); printf '  GAGAL %s (seharusnya tidak ada: %s)\n' "$1" "$2"
  else
    PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"
  fi
}
mulai() { printf '\n== %s\n' "$1"; }

# Jumlah tautan/formulir INTERNAL berakhiran .php (nilai yang memuat skema "https:"/"data:"
# dikecualikan — tautan ke aplikasi lain & ikon data-URI memang tidak dirapikan).
php_internal() { # berkas
  grep -oE '(href|action|src)="[^":]*\.php' "$1" 2>/dev/null | wc -l | tr -d ' '
}
bersih() { # berkas
  if grep -qEi "Fatal error|Uncaught|Warning:|Notice:|Deprecated:" "$1"; then
    echo "ADA-ERROR"
    grep -oEi "(Fatal error|Uncaught|Warning|Notice|Deprecated)[^<]{0,120}" "$1" | head -2 >&2
  else
    echo "BERSIH"
  fi
}

# ------------------------------------------------------------------ salinan
mkdir -p "$PUB"
cp -r "$APP" "$PUB/cbt"
chmod -R 777 "$PUB/cbt/data"
rm -f "$PUB/cbt/data/"*.sqlite "$PUB/cbt/data/"*.sqlite-wal "$PUB/cbt/data/"*.sqlite-shm \
      "$PUB/cbt/data/.schema_ok"
rm -rf "$PUB/cbt/data/sessions"
mkdir -p "$PUB/cbt/data/sessions"
chmod 777 "$PUB/cbt/data" "$PUB/cbt/data/sessions"
DB="$PUB/cbt/data/cbt.sqlite"
CBT_DB_FILE="$DB" $PHP "$PUB/cbt/fixture_cbt.php" >"$TMP/fixture.log" 2>&1 || {
  echo "GAGAL: fixture uji tidak berhasil"; cat "$TMP/fixture.log"; exit 1; }

( cd "$TMP" && $PHP -S "127.0.0.1:$PORT" -t "$PUB" "$ROUTER" >"$TMP/server.log" 2>&1 ) &
SRV=$!
trap 'kill $SRV 2>/dev/null; sleep 0.2; rm -rf "$TMP"' EXIT

SIAP=0
for _ in $(seq 1 80); do
  if [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 1 "$URL/login.php" 2>/dev/null)" = "200" ]; then SIAP=1; break; fi
  sleep 0.25
done
if [ "$SIAP" != "1" ]; then
  echo "GAGAL: server uji tidak siap di $URL"
  tail -5 "$TMP/server.log" 2>/dev/null
  exit 1
fi

token() { curl -s -b "$1" -c "$1" "$URL/$2" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//'; }
get() { # jar, path, [berkas]
  curl -s -b "$1" -c "$1" -o "${3:-$TMP/out.html}" -w '%{http_code}' "$URL/$2"
}
login() { # jar, user, sandi, [halaman-token]
  local jar="$1"
  rm -f "$jar"
  local t; t="$(token "$jar" "${4:-login}")"
  curl -s -b "$jar" -c "$jar" -o "$TMP/masuk.html" -w '%{http_code}' \
    --data-urlencode "csrf=$t" --data-urlencode "username=$2" \
    --data-urlencode "password=$3" "$URL/${4:-login}"
}

OP="$TMP/ck-operator.txt"
SA="$TMP/ck-super.txt"

# ============================================================================
mulai "1. Halaman masuk: alamat rapi & tanpa .php"
cek "login.php tetap 200"                 "200" "$(get "$TMP/j1" login.php "$TMP/login-php.html")"
cek "login (rapi) 200"                    "200" "$(get "$TMP/j1" login "$TMP/login-rapi.html")"
cek "isi alamat rapi = isi alamat .php"   "0"   "$(diff "$TMP/login-php.html" "$TMP/login-rapi.html" | wc -l | tr -d ' ')"
cek "halaman masuk: 0 tautan internal .php" "0" "$(php_internal "$TMP/login-php.html")"
cekada "halaman masuk: aset gaya tetap (versi APP_VERSION)" 'assets/style.css?v=' "$TMP/login-rapi.html"
cekada "halaman masuk: versi aplikasi $VER_APP" "v$VER_APP" "$TMP/login-rapi.html"
cek "halaman masuk bersih dari galat PHP" "BERSIH" "$(bersih "$TMP/login-rapi.html")"

mulai "2. Masuk (POST) melalui alamat rapi"
cek "POST login rapi (operator) → 302"   "302" "$(login "$OP" operator1 sandi12345 login)"
cek "dasbor akar aplikasi 200"          "200" "$(get "$OP" '' "$TMP/dash.html")"
cek "dasbor: 0 tautan internal .php"    "0"   "$(php_internal "$TMP/dash.html")"
cekada "dasbor: menu Jadwal & Token rapi"    'href="jadwal_token"' "$TMP/dash.html"
cekada "dasbor: menu Bank Soal rapi"         'href="bank_soal"' "$TMP/dash.html"
cekada "dasbor: menu Akun Saya rapi"         'href="akun"' "$TMP/dash.html"
cekada "dasbor: menu Keluar rapi"            'href="logout"' "$TMP/dash.html"
cek "dasbor bersih dari galat PHP"      "BERSIH" "$(bersih "$TMP/dash.html")"
cek "POST login rapi (Super Admin) → 302" "302" "$(login "$SA" admin admin123 login)"

mulai "3. Halaman dalam: alamat rapi = alamat .php (akun Operator)"
HAL="ujian ujian_edit bank_soal kelas mapel guru siswa hasil pengguna pengaturan akun
     jadwal_token pelanggaran template_impor siswa_export guru_export"
for hal in $HAL; do
  kode_php="$(get "$OP" "$hal.php" "$TMP/h-$hal-php.html")"
  kode_rapi="$(get "$OP" "$hal" "$TMP/h-$hal.html")"
  cek "halaman $hal: kode rapi = kode .php ($kode_php)" "$kode_php" "$kode_rapi"
  if [ "$kode_php" = "200" ]; then
    cek "halaman $hal: isi rapi = isi .php" "0" \
      "$(diff "$TMP/h-$hal-php.html" "$TMP/h-$hal.html" | wc -l | tr -d ' ')"
    cek "halaman $hal: 0 tautan/formulir .php" "0" "$(php_internal "$TMP/h-$hal.html")"
    cek "halaman $hal bersih dari galat PHP" "BERSIH" "$(bersih "$TMP/h-$hal.html")"
  fi
done

mulai "4. Halaman Super Admin (lintas sekolah) juga rapi"
HAL_SA="sekolah tarik_eguru log jenis_ujian soal_otomatis biaya_aktivasi logo"
for hal in $HAL_SA; do
  kode_php="$(get "$SA" "$hal.php" "$TMP/s-$hal-php.html")"
  kode_rapi="$(get "$SA" "$hal" "$TMP/s-$hal.html")"
  cek "halaman $hal: kode rapi = kode .php ($kode_php)" "$kode_php" "$kode_rapi"
  if [ "$kode_php" = "200" ]; then
    cek "halaman $hal: 0 tautan/formulir .php" "0" "$(php_internal "$TMP/s-$hal.html")"
    cek "halaman $hal bersih dari galat PHP" "BERSIH" "$(bersih "$TMP/s-$hal.html")"
  fi
done

mulai "5. Kueri & formulir diteruskan pada alamat rapi"
cek "kelas?edit=1 (rapi) = kelas.php?edit=1" "0" \
  "$(diff <(curl -s -b "$OP" -c "$OP" "$URL/kelas.php?edit=1") \
           <(curl -s -b "$OP" -c "$OP" "$URL/kelas?edit=1") | wc -l | tr -d ' ')"
cekada "isi formulir kelas tampil" 'name="aksi"' "$TMP/h-kelas.html"
cek "formulir kelas: aksi mengarah ke alamat rapi" "0" \
  "$(grep -oE 'action="[^"]*"' "$TMP/h-kelas.html" | grep -c '\.php')"

# POST tulis lewat ALAMAT RAPI: tambah kelas baru, lalu periksa isi basis data.
TOK="$(token "$OP" kelas)"
cek "POST kelas (rapi) → 302" "302" \
  "$(curl -s -b "$OP" -c "$OP" -o /dev/null -w '%{http_code}' \
      -d "csrf=$TOK" -d 'aksi=tambah' --data-urlencode 'nama=IX-RAPI' -d 'tingkat=9' \
      "$URL/kelas")"
cek "kelas baru tersimpan lewat alamat rapi" "1" \
  "$($PHP -r '$p=new PDO("sqlite:".$argv[1]); echo (int)$p->query("SELECT COUNT(*) FROM kelas WHERE nama=\"IX-RAPI\"")->fetchColumn();' "$DB")"

mulai "6. Lembar cetak & endpoint potongan HTML ikut rapi"
get "$OP" 'hasil?auto=0' "$TMP/hasil.html" >/dev/null
cek "halaman hasil: 0 tautan internal .php" "0" "$(php_internal "$TMP/hasil.html")"
UJ="$($PHP -r '$p=new PDO("sqlite:".$argv[1]); echo (int)$p->query("SELECT id FROM ujian ORDER BY id LIMIT 1")->fetchColumn();' "$DB")"
if [ "$UJ" != "0" ]; then
  get "$OP" "pantau_ujian?id=$UJ" "$TMP/pantau.html" >/dev/null
  cek "pantau_ujian (rapi): 0 tautan internal .php" "0" "$(php_internal "$TMP/pantau.html")"
  cekada "pantau_ujian (rapi) memuat ringkasan peserta" 'pantau-ringkas' "$TMP/pantau.html"
fi
get "$OP" 'cetak_siswa' "$TMP/cetak.html" >/dev/null
cek "lembar cetak siswa: 0 tautan internal .php" "0" "$(php_internal "$TMP/cetak.html")"
cekada "lembar cetak siswa: kop dokumen tercetak" '<!DOCTYPE html>' "$TMP/cetak.html"
cek "lembar cetak siswa bersih dari galat PHP" "BERSIH" "$(bersih "$TMP/cetak.html")"

mulai "7. Menu sidebar aktif tetap benar pada alamat rapi"
get "$OP" bank_soal "$TMP/nav.html" >/dev/null
cekada "menu Bank Soal tersorot" 'class="nav-item on" href="bank_soal"' "$TMP/nav.html"
get "$OP" akun "$TMP/nav2.html" >/dev/null
cekada "menu Akun Saya tersorot" 'class="nav-item on" href="akun"' "$TMP/nav2.html"

mulai "8. Alamat lama & pengalihan"
cek "…/index → 301"                     "301" "$(curl -s -o /dev/null -w '%{http_code}' "$URL/index")"
cek "…/index → akar aplikasi"           "$URL/" "$(curl -s -o /dev/null -w '%{redirect_url}' "$URL/index")"
cek "…/ujian/ → 301"                    "301" "$(curl -s -o /dev/null -w '%{http_code}' -b "$OP" "$URL/ujian/")"
cek "…/ujian/ → …/ujian"                "$URL/ujian" "$(curl -s -o /dev/null -w '%{redirect_url}' -b "$OP" "$URL/ujian/")"
cek "…/ujian/?a=1 → kueri dipertahankan" "$URL/ujian?a=1" \
  "$(curl -s -o /dev/null -w '%{redirect_url}' -b "$OP" "$URL/ujian/?a=1")"
cek "ujian.php tanpa pengalihan"        "200" "$(curl -s -o /dev/null -w '%{http_code}' -b "$OP" -c "$OP" "$URL/ujian.php")"
cek "keluar (rapi) → 302"               "302" "$(get "$OP" logout "$TMP/keluar.html")"
cek "keluar → Location rapi (login)"    "$URL/login" \
  "$(curl -s -o /dev/null -w '%{redirect_url}' -b "$SA" "$URL/logout" 2>/dev/null)"
cek "alamat berawalan ganda (…/cbt/cbt/) → 302" "302" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$URL/cbt/login")"
cek "alamat berawalan ganda dialihkan satu tingkat (…/cbt/login)" "$URL/login" \
  "$(curl -s -o /dev/null -w '%{redirect_url}' "$URL/cbt/login")"

mulai "9. Berkas biner & JSON tidak rusak oleh penyaring keluaran"
cek "masuk lagi (operator) untuk uji unduhan" "302" "$(login "$OP" operator1 sandi12345 login)"
kode_word="$(curl -s -b "$OP" -o "$TMP/bank.docx" -w '%{http_code}' "$URL/bank_soal_word")"
cek "unduhan Word (rapi) 200" "200" "$kode_word"
cek "unduhan Word tetap berkas ZIP (PK)" "PK" "$(head -c 2 "$TMP/bank.docx")"
kode_csv="$(curl -s -b "$OP" -o "$TMP/tpl.csv" -w '%{http_code}' "$URL/template_impor")"
cek "template CSV (rapi) 200" "200" "$kode_csv"
cek "template CSV tetap diawali BOM UTF-8 (tidak diubah penyaring)" "efbbbf" \
  "$(head -c 3 "$TMP/tpl.csv" | od -An -tx1 | tr -d ' \n')"
HASIL_UI=$($PHP -r '
  require $argv[1] . "/inc/config.php";
  require $argv[1] . "/inc/helpers.php";
  $biner = "PK\x03\x04PK\x03\x04" . str_repeat("\0", 32) . "href=\"akun.php\"";
  echo rapikan_keluaran_tautan($biner) === $biner ? "biner-utuh" : "biner-RUSAK";
  echo "|";
  echo rapikan_tautan_html("<!doctype html><a href=\"akun.php\">x</a>")
      === "<!doctype html><a href=\"akun\">x</a>" ? "html-dirapikan" : "html-TIDAK";
' "$PUB/cbt")
cek "penyaring keluaran: isi biner utuh & HTML dirapikan" "biner-utuh|html-dirapikan" "$HASIL_UI"

mulai "10. Penolong tautan_rapi()"
HASIL_RAPI=$($PHP -r '
  require $argv[1] . "/inc/config.php";
  require $argv[1] . "/inc/helpers.php";
  $kasus = [
    ["akun.php", "akun"],
    ["akun.php?x=1#y", "akun?x=1#y"],
    ["ujian_edit.php?id=3", "ujian_edit?id=3"],
    ["selesai.php?sesi=7", "selesai?sesi=7"],
    ["index.php", "./"],
    ["index.php?keluar=1", "./?keluar=1"],
    ["https://cbt-online.id/login.php", "https://cbt-online.id/login.php"],
    ["/cbt/akun.php", "/cbt/akun.php"],
    ["../akun.php", "../akun.php"],
    ["assets/style.css", "assets/style.css"],
  ];
  $salah = 0;
  foreach ($kasus as $k) { if (tautan_rapi($k[0]) !== $k[1]) { $salah++; } }
  echo $salah;
' "$PUB/cbt")
cek "tautan_rapi: 10 kasus sesuai (0 salah)" "0" "$HASIL_RAPI"

mulai "11. Perilaku jalur tak dikenal (tidak berubah)"
cek "jalur ngawur → dasbor (302 ke halaman masuk)" "302" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$URL/apa-saja-sekali")"
cek "jalur bertingkat → dasbor (302)" "302" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$URL/inc/init")"
cek "berkas .php yang tidak ada → dasbor (302)" "302" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$URL/tidak-ada.php")"
galat_log="$(grep -cEi 'PHP (Fatal|Parse|Warning)' "$TMP/server.log" 2>/dev/null || true)"
cek "tidak ada galat PHP di log server" "0" "${galat_log:-0}"

# ============================================================================
printf '\n========================================\n LULUS: %d   GAGAL: %d\n========================================\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
