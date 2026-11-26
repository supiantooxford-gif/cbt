#!/usr/bin/env bash
# =====================================================================================
# Uji PENARIKAN LEMBAGA BESAR dari e-GURU (v1.27.0).
#
# Latar (kejadian nyata): pemilik menarik MTs. Negeri 1 Kabupaten Gorontalo — 54 guru &
# 934 siswa — lewat halaman Tarik Data. Permintaan berakhir **HTTP 500 setelah ±31 detik**
# dan seluruh data di-rollback, karena aplikasi membuat akun per siswa memakai
# `password_hash()` (bcrypt ±60 ms) sehingga 934 siswa ≈ 58 detik > batas waktu PHP 30 detik.
#
# Perbaikan yang dijaga uji ini:
#   • `eguru_tarik_aman()` memanggil `set_time_limit(0)` + `ignore_user_abort(true)`;
#   • hash sandi awal siswa (`siswa123`) & guru (`guru123`) dibuat SEKALI per penarikan,
#     sehingga jumlah perhitungan bcrypt tidak lagi sebanyak jumlah siswa;
#   • hasilnya tetap benar: seluruh siswa & guru masuk, akun siswa benar-benar dapat dipakai
#     dengan sandi `siswa123`, dan tarik ulang tidak menggandakan apa pun.
#
# Mode MANDIRI (data aplikasi sebenarnya TIDAK disentuh): salinan aplikasi + basis data CBT +
# basis data e-GURU kecil di /tmp, lalu 400 siswa tambahan dibuat pada basis data e-GURU uji.
#   bash tests_cbt_tarik_besar.sh
# =====================================================================================
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
LULUS=0; GAGAL=0
ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }

KERJA="/tmp/cbt_besar_$$"; EGDIR="/tmp/cbt_besar_eg_$$"
rm -rf "$KERJA" "$EGDIR"; mkdir -p "$KERJA" "$EGDIR"
cp -r "$DIR"/. "$KERJA"/
rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
trap 'rm -rf "$KERJA" "$EGDIR"' EXIT
EGDB="$EGDIR/eguru_uji.sqlite"; DB="$KERJA/data/cbt.sqlite"
EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_eguru_uji.php" >/dev/null
CBT_DB_FILE="$DB" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

# Penolong: kueri CBT (PHP, supaya tidak bergantung pada sqlite3 CLI).
qCbt(){ DB="$DB" SQL="$1" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DB"), null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
echo (string) $p->query(getenv("SQL"))->fetchColumn();'; }

echo "== 0. Bukti perbaikan ada di kode =="
cari "$(cat "$DIR/inc/eguru.php")" 'set_time_limit(0)' "eguru_tarik_aman() melepas batas waktu PHP"
cari "$(cat "$DIR/inc/eguru.php")" 'ignore_user_abort(true)' "penarikan lanjut walau peramban terputus"
cari "$(cat "$DIR/inc/eguru.php")" '\$hashSiswa123 = password_hash' "hash sandi awal siswa dibuat sekali"
cari "$(cat "$DIR/inc/eguru.php")" 'static \$hashGuru123' "hash sandi awal guru dibuat sekali"

echo "== 1. Menyiapkan 400 siswa tambahan pada e-GURU uji =="
DB="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DB"), null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$p->beginTransaction();
$st = $p->prepare("INSERT INTO siswa (nis, nama, jenis_kelamin, kelas_id, status, aktif, sekolah_id, dibuat)
                   VALUES (?,?,?,?, \"aktif\", 1, 1, ?)");
$now = date("Y-m-d H:i:s");
for ($i = 1; $i <= 400; $i++) {
    $st->execute([sprintf("B%04d", $i), "Siswa Besar " . $i, $i % 2 ? "L" : "P", 11, $now]);
}
$p->commit();'
cek "basis data e-GURU uji berisi 404 siswa (4 asli + 400 baru)" \
  "$(DB="$EGDB" SQL="SELECT COUNT(*) FROM siswa WHERE sekolah_id = 1" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DB")); echo (int) $p->query(getenv("SQL"))->fetchColumn();')" "404"

echo "== 2. Keadaan CBT sebelum penarikan =="
A0=$(qCbt "SELECT COUNT(*) FROM users WHERE role = 'siswa'")
S0=$(qCbt "SELECT COUNT(*) FROM siswa")
SIS0=$(qCbt "SELECT COUNT(*) FROM siswa WHERE sekolah_id = 1")
ok "sebelum: $A0 akun siswa, $S0 siswa, $SIS0 siswa pada sekolah uji"

echo "== 3. Penarikan dijalankan & diukur waktunya =="
MULAI=$(date +%s)
HASIL=$(EGURU_DB_FILE="$EGDB" CBT_DB_FILE="$DB" KERJA="$KERJA" php -d extension=pdo -d extension=pdo_sqlite -r '
require getenv("KERJA") . "/inc/init.php";
require getenv("KERJA") . "/inc/eguru.php";
$_SESSION["user_id"] = 1;
$_SESSION["ctx_sekolah_id"] = (int) one("SELECT id FROM sekolah ORDER BY id LIMIT 1")["id"];
current_sekolah(true);
$h = eguru_tarik_aman();
if (isset($h["galat"])) { echo "galat|" . $h["galat"]; exit; }
echo "ok|siswa_total=", $h["siswa_total"], "|akun_siswa=", $h["akun_siswa"],
     "|siswa_baru=", $h["siswa_baru"], "|guru_total=", $h["guru_total"];
')
SELESAI=$(date +%s); DETIK=$((SELESAI - MULAI))
cari "$HASIL" '^ok|' "penarikan berhasil tanpa galat (bukan HTTP 500/rollback)"
cari "$HASIL" 'siswa_total=404' "seluruh 404 siswa e-GURU ikut masuk"
if [ "$DETIK" -le 25 ]; then
  ok "penarikan 404 siswa selesai dalam ${DETIK} detik (batas waktu PHP 30 detik tidak tertembus)"
else
  no "penarikan 404 siswa terlalu lama: ${DETIK} detik (harap ≤ 25)"
fi
AKUN_HASIL=$(printf '%s' "$HASIL" | sed 's/.*akun_siswa=\([0-9]*\).*/\1/')

echo "== 4. Hasil di basis data CBT =="
A1=$(qCbt "SELECT COUNT(*) FROM users WHERE role = 'siswa'")
S1=$(qCbt "SELECT COUNT(*) FROM siswa")
cek "jumlah akun siswa bertambah tepat sebanyak yang dilaporkan penarikan" "$((A1 - A0))" "$AKUN_HASIL"
cek "jumlah data siswa bertambah tepat sebanyak siswa baru yang dilaporkan" \
  "$((S1 - S0))" "$(printf '%s' "$HASIL" | sed 's/.*siswa_baru=\([0-9]*\).*/\1/')"
cek "jumlah data siswa CBT = siswa awal + siswa baru" "$S1" \
  "$((S0 + $(printf '%s' "$HASIL" | sed 's/.*siswa_baru=\([0-9]*\).*/\1/')))"
SALAH=$(qCbt "SELECT COUNT(*) FROM users WHERE role = 'siswa' AND sandi_info = 'siswa123' AND password = ''")
BEDA=$(qCbt "SELECT COUNT(DISTINCT password) FROM users WHERE role = 'siswa' AND sandi_info = 'siswa123'")
UJI=$(DB="$DB" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DB"), null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$n = 0; $salah = 0;
foreach ($p->query("SELECT password FROM users WHERE role = \"siswa\" AND sandi_info = \"siswa123\"") as $r) {
  $n++; if (!password_verify("siswa123", (string) $r["password"])) { $salah++; }
}
echo $n, "|", $salah;')
cari "$UJI" '^[1-9][0-9]*\|0$' "seluruh akun siswa baru benar-benar dapat dipakai dengan sandi siswa123"
cek "hash sandi awal siswa hanya dibuat SEKALI (bukan satu per akun)" "$BEDA" "1"

echo "== 5. Tarik ulang tidak menggandakan =="
HASIL2=$(EGURU_DB_FILE="$EGDB" CBT_DB_FILE="$DB" KERJA="$KERJA" php -d extension=pdo -d extension=pdo_sqlite -r '
require getenv("KERJA") . "/inc/init.php";
require getenv("KERJA") . "/inc/eguru.php";
$_SESSION["user_id"] = 1;
$_SESSION["ctx_sekolah_id"] = (int) one("SELECT id FROM sekolah ORDER BY id LIMIT 1")["id"];
current_sekolah(true);
$h = eguru_tarik_aman();
echo "siswa=", $h["siswa_total"], " baru=", $h["siswa_baru"], " akun=", $h["akun_siswa"];')
cari "$HASIL2" 'siswa=404 baru=0 akun=0' "tarik ulang: 0 siswa baru & 0 akun baru (idempoten)"

echo
echo "== Ringkasan =="
echo "  LULUS: $LULUS   GAGAL: $GAGAL"
if [ "$GAGAL" -eq 0 ]; then echo "  SEMUA PEMERIKSAAN LULUS"; else echo "  ADA PEMERIKSAAN YANG GAGAL"; fi
[ "$GAGAL" -eq 0 ]
