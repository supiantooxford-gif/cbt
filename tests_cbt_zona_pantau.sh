#!/usr/bin/env bash
# =====================================================================================
# Uji fitur v1.33.0 — ZONA WAKTU JADWAL (WIB/WITA/WIT) + "LIHAT UJIAN" (pantau peserta).
#
# Permintaan pemilik:
#   *"Untuk pengaturan jam tambahkan WIB, WIT, WITA agar menyesuaikan dengan jam dimana
#     lokasinya dan komputer masing-masing."*
#   *"Dibawah Atur tambahkan fitur Lihat ujian … menampilkan data siswa yang sementara
#     mengerjakan ujian dengan menampilkan Nomer, nama siswa, NISN, kelas, Status (sedang ujian
#     atau selesai), pelanggaran (berapa kali membuka tab lain)."*
#
# A. Skema & penolong zona (konversi dua arah, zona tak sah, format tampilan)
# B. Simpan jadwal pada zona WITA/WIT lewat HTTP (nilai tersimpan tetap WIB) + tampilannya
# C. Halaman Jadwal & Token: pilihan zona, tombol Lihat Ujian, popup pantau
# D. Endpoint `pantau_ujian.php`: hak akses, isi kolom, urutan, pelanggaran, anti-IDOR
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
  for _p in $(seq 8770 8809); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_zona_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

  cat > "$KERJA/_siap_zona.php" <<'PHP'
<?php
// Menyiapkan bahan uji zona waktu & pantau peserta pada SALINAN basis data di /tmp.
require __DIR__ . '/inc/init.php';
$now = date('Y-m-d H:i:s');
$sid = (int) val('SELECT id FROM sekolah ORDER BY id LIMIT 1', [], 0);
$kelasA = (int) val('SELECT id FROM kelas WHERE sekolah_id = ? AND nama = ?', [$sid, 'VII-A'], 0);

// Siswa tambahan: satu SEDANG mengerjakan dengan 2 pelanggaran, satu sudah SELESAI.
$tambah = function (string $nis, string $nama, int $kelas) use ($sid, $now): int {
    $ada = one('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, $nis]);
    if ($ada) { return (int) $ada['id']; }
    q('INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, aktif, status, dibuat)
       VALUES (?,?,?,?,?,?,1,"aktif",?)',
        [$sid, $nis, '00' . $nis, $nama, 'L', $kelas, $now]);
    return (int) db()->lastInsertId();
};
$swA = (int) val('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, 'S-001'], 0);
$swB = (int) val('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, 'S-002'], 0);
$swC = $tambah('S-003', 'Cahya Sedang Ujian', $kelasA);
$swD = $tambah('S-004', 'Dewi Sudah Selesai', $kelasA);
$tambah('S-005', 'Eka Belum Masuk', $kelasA); // TIDAK punya sesi -> tidak tampil sebagai baris

$ujianId = (int) val('SELECT id FROM ujian WHERE sekolah_id = ? ORDER BY id LIMIT 1', [$sid], 0);
q('UPDATE ujian SET mulai = ?, selesai = ?, zona = ?, status = ? WHERE id = ?',
    ['2026-12-03 06:00:00', '2026-12-03 08:30:00', 'WITA', 'aktif', $ujianId]);

$sesi = function (int $sw, string $status, ?string $selesai, int $langgar) use ($sid, $ujianId, $now): void {
    q('DELETE FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?', [$ujianId, $sw]);
    q('INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, pelanggaran, nilai)
       VALUES (?,?,?,?,?,?,?,?)',
        [$sid, $ujianId, $sw, $now, $selesai, $status, $langgar, $status === 'dikumpulkan' ? 80 : null]);
};
$sesi($swA, 'mengerjakan', null, 0);   // sedang ujian, tanpa pelanggaran
$sesi($swC, 'mengerjakan', null, 2);   // sedang ujian, 2 pelanggaran
$sesi($swD, 'dikumpulkan', $now, 3);   // selesai, 3 pelanggaran

// Sekolah lain + ujiannya (uji anti-IDOR).
if (!val('SELECT id FROM sekolah WHERE nama = ?', ['MA Sekolah Lain'])) {
    q('INSERT INTO sekolah (nama, jenjang, verifikasi, aktif, tahun_ajaran, semester, kkm, aktivasi, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?)',
        ['MA Sekolah Lain', 'SMP/MTs', 'disetujui', 1, '2025/2026', 'Ganjil', 75, 'permanen', $now]);
}
$sid2 = (int) val('SELECT id FROM sekolah WHERE nama = ?', ['MA Sekolah Lain'], 0);
$ujian2 = (int) val('SELECT id FROM ujian WHERE sekolah_id = ? LIMIT 1', [$sid2], 0);
if ($ujian2 <= 0) {
    q('INSERT INTO ujian (sekolah_id, judul, jenis_ujian, durasi, status, dibuat, diubah)
       VALUES (?,?,?,?,?,?,?)', [$sid2, 'Ujian Sekolah Lain', 'Ulangan Harian', 60, 'aktif', $now, $now]);
    $ujian2 = (int) db()->lastInsertId();
}
echo "bahan uji siap: ujian=$ujianId ujian_lain=$ujian2\n";
PHP
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/_siap_zona.php"
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_zona_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  LOG="/tmp/cbt_zona_srv_$$.log"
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
  # SQL dikirim lewat variabel lingkungan supaya tanda kutipnya tidak bertabrakan dengan
  # satu-liner PHP (pernah membuat SQL terbaca sebagai kode -> "Parse error").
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
UJ2=$(qdb "SELECT id FROM ujian WHERE sekolah_id=(SELECT id FROM sekolah WHERE nama='MA Sekolah Lain') LIMIT 1")
[ -n "$UJ" ] || { echo "Ujian uji tidak ditemukan"; exit 1; }

echo "== A. Skema & penolong zona waktu =="
cek "SCHEMA_VERSION naik ke 11" "$(grep -o "const SCHEMA_VERSION = '[0-9]*'" "$APP/inc/db.php" | head -1 | grep -o "[0-9]\+")" "11"
cari "$(cat "$APP/inc/db.php")" "'zona'" "kolom ujian.zona terdaftar di SCHEMA_KOLOM_WAJIB"
cari "$(cat "$APP/inc/db.php")" "db_add_column(\$pdo, 'ujian', 'zona'" "migrasi v11 menambah kolom zona"
cari "$(cat "$APP/inc/config.php")" "UJIAN_ZONA" "konstanta daftar zona ada"
cari "$(cat "$APP/inc/jadwal"* 2>/dev/null || cat "$APP/jadwal_token.php")" "zona_ujian_list()" "halaman memakai daftar zona dari konfigurasi"
cek "APP_VERSION minimal 1.33.0" "$(php -r 'require "'"$APP"'/inc/config.php"; echo version_compare(APP_VERSION, "1.33.0", ">=") ? "ya" : "tidak";')" "ya"

ZONA=$(cd "$APP" && CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite -r '
require "inc/init.php";
$out = [];
$out[] = zona_ujian_sah("wita");
$out[] = zona_ujian_sah("WIT");
$out[] = zona_ujian_sah("XYZ");
$out[] = zona_ujian_sah("");
$out[] = (string) ujian_zona_ke_lokal("2026-12-03 06:00:00", "WITA");
$out[] = (string) ujian_zona_dari_lokal("2026-12-03 07:00:00", "WITA");
$out[] = (string) ujian_zona_dari_lokal("2026-12-03 07:00:00", "WIT");
$out[] = (string) ujian_zona_ke_lokal("2026-12-03 23:00:00", "WIT");
$out[] = waktu_zona_id("2026-12-03 06:00:00", "WITA");
$out[] = waktu_zona_id("2026-12-03 06:00:00", "WIB");
$out[] = ujian_zona(["zona" => "WIT"]);
$out[] = ujian_zona([]);
$out[] = var_export(ujian_zona_ke_lokal("", "WITA"), true);
$out[] = zona_ujian_label("WITA");
echo implode("|", $out);
')
IFS='|' read -r z1 z2 z3 z4 z5 z6 z7 z8 z9 z10 z11 z12 z13 z14 <<< "$ZONA"
cek "zona 'wita' dibakukan jadi WITA" "$z1" "WITA"
cek "zona 'WIT' diterima apa adanya" "$z2" "WIT"
cek "zona tak dikenal jatuh ke WIB" "$z3" "WIB"
cek "zona kosong jatuh ke WIB" "$z4" "WIB"
cek "jam tersimpan 06:00 WIB -> 07:00 WITA" "$z5" "2026-12-03 07:00:00"
cek "jam diketik 07:00 WITA -> tersimpan 06:00 WIB" "$z6" "2026-12-03 06:00:00"
cek "jam diketik 07:00 WIT -> tersimpan 05:00 WIB" "$z7" "2026-12-03 05:00:00"
cek "penggeseran melewati batas hari (23:00 WIB -> 01:00 WIT besoknya)" "$z8" "2026-12-04 01:00:00"
cek "tampilan jam memuat label zona (07:00 WITA)" "$z9" "3 Desember 2026, 07:00 WITA"
cek "tampilan WIB tetap ditulis WIB" "$z10" "3 Desember 2026, 06:00 WIB"
cek "zona baris ujian dibaca dari kolom zona" "$z11" "WIT"
cek "baris lama tanpa zona dianggap WIB" "$z12" "WIB"
cek "tanggal kosong tidak menghasilkan waktu" "$z13" "NULL"
cek "label zona panjang memuat UTC" "$z14" "WITA (UTC+8)"

echo "== B. Simpan jadwal pada zona WITA lewat HTTP =="
OP=/tmp/cbt_zona_op.jar
masuk "$OP" operator1 sandi12345
T=$(csrf "$OP" jadwal_token.php)
curl -s -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d "aksi=jadwal" -d "id=$UJ" \
  -d "zona=WITA" -d "mulai=2027-01-10T07:00" -d "selesai=2027-01-10T09:30" -d "aktifkan=1" \
  "$BASE/jadwal_token.php"
cek "mulai tersimpan pada acuan WIB (06:00)" "$(qdb "SELECT mulai FROM ujian WHERE id=$UJ")" "2027-01-10 06:00:00"
cek "selesai tersimpan pada acuan WIB (08:30)" "$(qdb "SELECT selesai FROM ujian WHERE id=$UJ")" "2027-01-10 08:30:00"
cek "zona ujian tersimpan WITA" "$(qdb "SELECT zona FROM ujian WHERE id=$UJ")" "WITA"
cek "ujian menjadi aktif" "$(qdb "SELECT status FROM ujian WHERE id=$UJ")" "aktif"
HAL=$(curl -s -b "$OP" "$BASE/jadwal_token.php")
cari "$HAL" "10 Januari 2027, 07:00 WITA" "kolom Jadwal menampilkan jam pada zona WITA"
cari "$HAL" "10 Januari 2027, 09:30 WITA" "jam selesai juga pada zona WITA"
cari "$HAL" "WITA (UTC+8)" "pesan simpan menyebut zona yang dipakai"
cari "$HAL" 'value="2027-01-10T07:00"' "popup Atur berisi jam LOKAL (07:00), bukan jam tersimpan"

# Zona tak sah ditolak dengan jatuh ke WIB (jam tidak digeser).
T=$(csrf "$OP" jadwal_token.php)
curl -s -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d "aksi=jadwal" -d "id=$UJ" \
  -d "zona=ZZZ" -d "mulai=2027-02-01T08:00" -d "selesai=2027-02-01T10:00" \
  "$BASE/jadwal_token.php"
cek "zona tak sah disimpan sebagai WIB" "$(qdb "SELECT zona FROM ujian WHERE id=$UJ")" "WIB"
cek "jam pada zona tak sah tidak digeser" "$(qdb "SELECT mulai FROM ujian WHERE id=$UJ")" "2027-02-01 08:00:00"

# Zona WIT: 07:00 WIT = 05:00 WIB.
T=$(csrf "$OP" jadwal_token.php)
curl -s -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d "aksi=jadwal" -d "id=$UJ" \
  -d "zona=WIT" -d "mulai=2027-03-05T07:00" -d "selesai=2027-03-05T09:00" \
  "$BASE/jadwal_token.php"
cek "zona WIT: 07:00 WIT tersimpan 05:00 WIB" "$(qdb "SELECT mulai FROM ujian WHERE id=$UJ")" "2027-03-05 05:00:00"
HAL=$(curl -s -b "$OP" "$BASE/jadwal_token.php")
cari "$HAL" "5 Maret 2027, 07:00 WIT" "jam tampil kembali pada zona WIT"

# Validasi lama tetap berlaku.
T=$(csrf "$OP" jadwal_token.php)
curl -s -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d "aksi=jadwal" -d "id=$UJ" \
  -d "zona=WITA" -d "mulai=2027-04-01T10:00" -d "selesai=2027-04-01T09:00" \
  "$BASE/jadwal_token.php"
cari "$(curl -s -b "$OP" "$BASE/jadwal_token.php")" "Waktu selesai harus setelah waktu mulai" \
  "selesai sebelum mulai tetap ditolak"

echo "== C. Halaman Jadwal & Token: pilihan zona + tombol Lihat Ujian =="
HAL=$(curl -s -b "$OP" "$BASE/jadwal_token.php")
cari "$HAL" 'select name="zona"' "popup Atur punya pilihan zona waktu"
for z in "WIB (UTC+7)" "WITA (UTC+8)" "WIT (UTC+9)"; do
  cari "$HAL" "$z" "pilihan zona \"$z\" tersedia"
done
cari "$HAL" 'data-pantau="'"$UJ"'"' "tombol Lihat Ujian menunjuk ujian pada barisnya"
cari "$HAL" 'id="dlgPantau"' "popup pantau peserta tersedia di halaman"
cari "$HAL" "data-pantau-muat" "tombol Muat ulang pada popup pantau ada"
tidakk "$HAL" "detail-aksi" "panel sempit lama tetap tidak ada"
cari "$HAL" "Lihat Ujian" "label tombol sesuai permintaan pemilik"

echo "== D. Endpoint pantau_ujian.php =="
H=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=$UJ")
cek "belum masuk: dialihkan (302)" "$H" "302"

GURU=/tmp/cbt_zona_guru.jar
masuk "$GURU" ahmad guru123
H=$(curl -s -b "$GURU" -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=$UJ")
cek "guru tidak boleh memantau (403)" "$H" "403"

SW=/tmp/cbt_zona_siswa.jar
masuk "$SW" siswa2 siswa123
H=$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=$UJ")
cek "siswa tidak boleh memantau (403)" "$H" "403"
# Siswa yang SESI UJIANNYA masih berjalan memang dikunci aplikasi (gerbang_ujian_siswa) -> 302.
SW2=/tmp/cbt_zona_siswa2.jar
masuk "$SW2" siswa1 siswa123
H=$(curl -s -b "$SW2" -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=$UJ")
cek "siswa yang sedang ujian dikunci ke halaman ujian (302)" "$H" "302"

H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=$UJ")
cek "operator dapat membuka pemantauan (200)" "$H" "200"
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=999999")
cek "ujian tak dikenal -> 404" "$H" "404"
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=$UJ2")
cek "ujian sekolah lain -> 404 (anti-IDOR)" "$H" "404"
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/pantau_ujian.php?id=abc")
cek "id bukan angka -> 404" "$H" "404"

P=$(curl -s -b "$OP" "$BASE/pantau_ujian.php?id=$UJ")
for k in "No" "Nama Siswa" "NISN" "Kelas" "Status" "Pelanggaran"; do
  cari "$P" ">$k<" "kolom \"$k\" ada pada tabel pantau"
done
cari "$P" "Cahya Sedang Ujian" "nama siswa yang sedang ujian tampil"
cari "$P" "Dewi Sudah Selesai" "nama siswa yang sudah selesai tampil"
cari "$P" "Rizki Pratama" "siswa lain yang sedang ujian juga tampil"
tidakk "$P" "Eka Belum Masuk" "siswa tanpa sesi tidak dijadikan baris (hanya ringkasan)"
cari "$P" "00S-003" "NISN siswa tampil"
cari "$P" "VII-A" "kelas siswa tampil"
cari "$P" "Sedang ujian" "status 'Sedang ujian' ada"
cari "$P" "Selesai" "status 'Selesai' ada"
cari "$P" "2 kali" "pelanggaran 2 kali tampil apa adanya"
cari "$P" "3 kali" "pelanggaran 3 kali tampil apa adanya"
cari "$P" "Batas 3 kali" "batas pelanggaran dijelaskan"
cari "$P" "Sedang ujian: 2" "ringkasan jumlah peserta yang sedang ujian"
cari "$P" "Selesai: 1" "ringkasan jumlah peserta yang selesai"
cari "$P" "Belum masuk: 2" "ringkasan jumlah siswa yang belum masuk (5 peserta - 3 sesi)"
tidakk "$P" "<html" "respons berupa potongan HTML (bukan halaman penuh)"
cari "$(curl -sI -b "$OP" "$BASE/pantau_ujian.php?id=$UJ" | tr -d '\r')" "no-store" \
  "respons pantau tidak di-cache peramban"

# Urutan: sesi yang masih berjalan di atas yang sudah selesai.
URUT=$(printf '%s' "$P" | grep -o 'Cahya Sedang Ujian\|Dewi Sudah Selesai' | head -2 | tr '\n' '|')
cek "peserta sedang ujian diurutkan lebih dulu" "$URUT" "Cahya Sedang Ujian|Dewi Sudah Selesai|"

# Semua sesi pada ujian ini sudah ditutup -> tidak ada yang "Sedang ujian".
qdb "UPDATE sesi_ujian SET status='dikumpulkan', selesai=datetime('now') WHERE ujian_id=$UJ" >/dev/null
P2=$(curl -s -b "$OP" "$BASE/pantau_ujian.php?id=$UJ")
cari "$P2" "Sedang ujian: 0" "tanpa sesi berjalan: ringkasan 'Sedang ujian: 0' dicetak apa adanya"
cari "$P2" "Selesai: 3" "semua sesi terhitung selesai"

echo "== E. Cadangan: ujian tanpa peserta =="
UJKOSONG=$(qdb "SELECT (SELECT MAX(id) FROM ujian WHERE sekolah_id=1) + 100")
qdb "INSERT INTO ujian (sekolah_id, judul, jenis_ujian, durasi, status, dibuat, diubah) VALUES (1,'Ujian Tanpa Peserta','Ulangan Harian',60,'aktif',datetime('now'),datetime('now'))" >/dev/null
UJKOSONG=$(qdb "SELECT id FROM ujian WHERE judul='Ujian Tanpa Peserta' LIMIT 1")
P3=$(curl -s -b "$OP" "$BASE/pantau_ujian.php?id=$UJKOSONG")
cari "$P3" "Belum ada siswa yang masuk mengerjakan ujian ini" "keadaan kosong dijelaskan"
cari "$P3" "Peserta: 0" "ringkasan peserta 0 untuk ujian tanpa kelas sasaran"

echo "== F. Sintaks & log server =="
for f in jadwal_token.php pantau_ujian.php inc/helpers.php inc/db.php inc/config.php; do
  if php -l "$APP/$f" >/dev/null 2>&1; then ok "sintaks $f benar"; else no "sintaks $f salah"; fi
done
if grep -qiE 'PHP (Warning|Notice|Fatal)|Uncaught' "$LOG" 2>/dev/null; then
  grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' "$LOG" | head -5
  no "tanpa galat PHP pada log server"
else
  ok "tanpa galat PHP pada log server"
fi

echo
echo "== HASIL: $LULUS lulus, $GAGAL gagal =="
[ "$GAGAL" -eq 0 ]
