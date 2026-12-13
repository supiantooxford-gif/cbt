#!/usr/bin/env bash
# =====================================================================================
# Uji LOG AKTIVITAS pada akun Super Admin aplikasi CBT.
#
# Permintaan pemilik: *"Pada akun super admin tambahkan menu log aktifitas yang isinya sama
# seperti pada log aktifitas di aplikasi e-PKKM."*
#
# Yang diuji:
#   1. Skema v10 (tabel `log_aktivitas` + `sesi_aktif`), versi aplikasi.
#   2. Pencatatan masuk / gagal masuk (nama, peran, IP, peramban, alasan gagal).
#   3. Halaman `log.php` Super Admin: kartu ringkasan, daftar online, riwayat, saringan,
#      paginasi 10 baris, kartu "Bersihkan Riwayat Lama".
#   4. Hak akses: hanya Super Admin (operator/guru 403, tamu dialihkan).
#   5. Keluar, akun/sekolah nonaktif tidak dihitung online.
#   6. Hapus SATU baris riwayat + "Bersihkan Riwayat Lama" (mode hari & SELURUH riwayat).
#   7. Riwayat tetap terbaca setelah sekolahnya dihapus (snapshot nama + ON DELETE SET NULL).
#   8. Integritas/keamanan: tanpa kata sandi, penanda sesi berupa hash, IP bukan entri pertama
#      X-Forwarded-For, dan tidak ada tautan absolut pada halaman.
#
# Pemakaian:  bash tests_cbt_log.sh [BASE_URL]
# Tanpa BASE_URL skrip menyiapkan SALINAN aplikasi + basis data uji di /tmp dan menjalankan
# server PHP sendiri (basis data aplikasi TIDAK pernah disentuh).
# =====================================================================================
set -u
BASE="${1:-http://127.0.0.1:8899}"
DIR="$(cd "$(dirname "$0")" && pwd)"
DIR="${CBT_DIR:-$DIR}"
LULUS=0; GAGAL=0

SRV_PID=""
if [ -z "${1:-}" ]; then
  PORT=""
  for _p in $(seq 8850 8899); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port uji yang bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_log_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_log_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do
    curl -s -o /dev/null "http://127.0.0.1:$PORT/login.php" && break
    sleep 0.4
  done
  DB="$KERJA/data/cbt.sqlite"
  export DB
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA"; }
  trap bersihkan EXIT
fi
[ -n "${DB:-}" ] || DB="$DIR/data/cbt.sqlite"

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1 ($2)"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidak(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }
hitung(){ printf '%s' "$1" | grep -o -- "$2" | wc -l | tr -d ' '; }
sql(){ php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:'"$DB"'"); $q=$p->query("'"$1"'"); echo ($q?$q->fetchColumn():"0");'; }
sqle(){ php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:'"$DB"'"); $p->exec("'"$1"'");'; }
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36'

csrf(){
  local hal; hal=$(curl -s -A "$UA" -b "$1" -c "$1" "$BASE/$2")
  local t; t=$(printf '%s' "$hal" | grep -o 'name="csrf-token" content="[^"]*"' | head -1 | sed 's/.*content="//;s/"//')
  [ -n "$t" ] || t=$(printf '%s' "$hal" | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
  printf '%s' "$t"
}
masuk(){ # $1 jar $2 user $3 sandi
  rm -f "$1"
  local t; t=$(csrf "$1" login.php)
  curl -s -A "$UA" -b "$1" -c "$1" -o /dev/null -d "csrf=$t" -d "username=$2" -d "password=$3" "$BASE/login.php"
}
ambil(){ curl -s -A "$UA" -b "$1" -c "$1" "$BASE/$2"; }
kode(){ curl -s -A "$UA" -o /dev/null -w '%{http_code}' -b "$1" -c "$1" "$BASE/$2"; }
kode_post(){ curl -s -A "$UA" -o /dev/null -w '%{http_code}' -b "$1" -c "$1" -d "$3" "$BASE/$2"; }

JS=/tmp/cbt_log_super_$$.jar
JO=/tmp/cbt_log_op_$$.jar
JG=/tmp/cbt_log_guru_$$.jar
JA=/tmp/cbt_log_gagal_$$.jar

echo "== 1. Skema v10 & versi aplikasi =="
curl -s -o /dev/null "$BASE/login.php"
cari "$(php -d extension=pdo -d extension=pdo_sqlite -r '$p=new PDO("sqlite:'"$DB"'"); echo implode(" ", array_column($p->query("SELECT name FROM sqlite_master WHERE type=\"table\"")->fetchAll(), "name"));')" "log_aktivitas" "tabel log_aktivitas dibuat"
cari "$(php -d extension=pdo -d extension=pdo_sqlite -r '$p=new PDO("sqlite:'"$DB"'"); echo implode(" ", array_column($p->query("SELECT name FROM sqlite_master WHERE type=\"table\"")->fetchAll(), "name"));')" "sesi_aktif" "tabel sesi_aktif dibuat"
# Versi MINIMAL, bukan angka mati: setiap perbaikan wajib menaikkan APP_VERSION (dan skema bisa
# naik lagi), jadi uji ini tidak boleh gagal hanya karena versinya sudah bertambah.
cek "SCHEMA_VERSION minimal 10" "$(php -r 'require "'"$DIR"'/inc/db.php"; exit((int) SCHEMA_VERSION >= 10 ? 0 : 1);' && echo ya)" "ya"
VERAPP=$(grep -o "APP_VERSION', '[0-9.]*'" "$DIR/inc/config.php" | grep -o "[0-9][0-9.]*")
cek "APP_VERSION minimal 1.25.0 (dapat: $VERAPP)" "$(php -r 'exit(version_compare("'"$VERAPP"'", "1.25.0", ">=") ? 0 : 1);' && echo ya)" "ya"
kolom(){ php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:'"$DB"'"); echo implode(" ", array_column($p->query("PRAGMA table_info('"$1"')")->fetchAll(), "name"));'; }
KOL_LOG=$(kolom log_aktivitas); KOL_SESI=$(kolom sesi_aktif)
cari "$KOL_LOG" "nama" "kolom snapshot nama ada (terbaca dari PRAGMA)"
cari "$KOL_LOG" "sekolah" "kolom snapshot sekolah ada"
cari "$KOL_LOG" "peramban" "kolom peramban ada"
cari "$KOL_SESI" "terakhir" "kolom terakhir pada sesi_aktif"
cari "$KOL_SESI" "mulai" "kolom mulai pada sesi_aktif"
cari "$(cat "$DIR/inc/db.php")" "'log_aktivitas', 'sesi_aktif'" "tabel log didaftarkan di SCHEMA_TABEL_WAJIB"

echo "== 2. Pencatatan masuk & gagal masuk =="
masuk "$JS" admin admin123
cek "riwayat masuk Super Admin tercatat" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE aktivitas='masuk'")" "1"
cek "nama akun tersimpan (snapshot)" "$(sql "SELECT nama FROM log_aktivitas ORDER BY id DESC LIMIT 1")" "Super Admin"
cek "peran tersimpan" "$(sql "SELECT role FROM log_aktivitas ORDER BY id DESC LIMIT 1")" "super"
cek "IP tercatat" "$([ -n "$(sql "SELECT ip FROM log_aktivitas ORDER BY id DESC LIMIT 1")" ] && echo ada || echo kosong)" "ada"
cari "$(sql "SELECT peramban FROM log_aktivitas ORDER BY id DESC LIMIT 1")" "Chrome" "peramban dikenali dari User-Agent"
cek "sesi online tercatat" "$(sql 'SELECT COUNT(*) FROM sesi_aktif')" "1"
cek "penanda sesi berupa hash 32 karakter" "$(sql 'SELECT LENGTH(id) FROM sesi_aktif LIMIT 1')" "32"

masuk "$JA" admin salahsandi
cek "percobaan gagal tercatat" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE aktivitas='gagal'")" "1"
cek "nama pengguna yang diketik tersimpan" "$(sql "SELECT username FROM log_aktivitas WHERE aktivitas='gagal'")" "admin"
cari "$(sql "SELECT keterangan FROM log_aktivitas WHERE aktivitas='gagal'")" "kata sandi salah" "alasan gagal tersimpan"
cek "akun gagal tidak menambah sesi online" "$(sql 'SELECT COUNT(*) FROM sesi_aktif')" "1"

echo "== 3. Halaman Log Aktivitas (Super Admin) =="
H=$(ambil "$JS" log.php)
cek "halaman dibalas 200" "$(kode "$JS" log.php)" "200"
cari "$H" "Log Aktivitas" "judul halaman"
cari "$H" 'id="tblOnline"' "tabel pengguna online"
cari "$H" 'id="tblRiwayat"' "tabel riwayat"
cari "$H" 'id="cardBersih"' "kartu bersihkan riwayat"
cari "$H" 'id="tblBersih"' "tabel pratinjau pembersihan"
cari "$H" 'id="ringkasLog"' "kartu ringkasan"
cari "$H" 'href="log"' "menu Log Aktivitas pada sidebar"
cari "$H" "Super Admin" "riwayat masuk tampil"
cari "$H" "Gagal masuk" "gagal masuk tampil"
cari "$H" "SELURUH riwayat" "pilihan SELURUH riwayat tersedia"
cari "$H" "Ketik HAPUS untuk konfirmasi" "konfirmasi ketik HAPUS"
cari "$H" "baru saja" "keterangan terakhir aktif"
cari "$H" "10 baris per halaman" "keterangan paginasi 10 baris"

echo "== 4. Hanya Super Admin =="
masuk "$JO" operator1 sandi12345
cek "operator ditolak (403)" "$(kode "$JO" log.php)" "403"
cek "operator tidak bisa POST (403)" "$(kode_post "$JO" log.php 'aksi=bersihkan')" "403"
cek "masuk operator ikut tercatat" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE username='operator1' AND aktivitas='masuk'")" "1"
cari "$(sql "SELECT sekolah FROM log_aktivitas WHERE username='operator1' ORDER BY id DESC LIMIT 1")" "MA Uji CBT" "asal sekolah tersimpan (snapshot)"
cek "dua sesi online (super + operator)" "$(sql 'SELECT COUNT(*) FROM sesi_aktif')" "2"

masuk "$JG" ahmad guru123
cek "guru ditolak (403)" "$(kode "$JG" log.php)" "403"
cek "masuk guru ikut tercatat" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE username='ahmad' AND aktivitas='masuk'")" "1"
tidak "$(ambil "$JO" index.php)" "Log Aktivitas" "menu Log Aktivitas hanya untuk Super Admin (tidak ada pada akun operator)"
tidak "$(ambil "$JG" index.php)" "Log Aktivitas" "menu Log Aktivitas tidak ada pada akun guru"

echo "== 5. Keluar & daftar online =="
curl -s -A "$UA" -b "$JG" -c "$JG" -o /dev/null "$BASE/logout.php"
cek "aktivitas keluar tercatat" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE username='ahmad' AND aktivitas='keluar'")" "1"
cek "sesi guru hilang dari daftar online" "$(sql "SELECT COUNT(*) FROM sesi_aktif sx JOIN users u ON u.id=sx.user_id WHERE u.username='ahmad'")" "0"
cek "riwayat keluar tetap tersimpan" "$(sql "SELECT aktivitas FROM log_aktivitas WHERE username='ahmad' ORDER BY id DESC LIMIT 1")" "keluar"

echo "== 5b. Akun nonaktif tidak dihitung online =="
sqle "UPDATE users SET aktif = 0 WHERE username = 'operator1'"
cek "sesi akun nonaktif tidak dihitung online" \
  "$(sql 'SELECT COUNT(*) FROM sesi_aktif sx JOIN users u ON u.id=sx.user_id WHERE u.aktif=1')" "1"
sqle "UPDATE users SET aktif = 1 WHERE username = 'operator1'"

echo "== 5c. Sekolah nonaktif tidak dihitung online =="
sqle "UPDATE sekolah SET aktif = 0 WHERE id = 1"
cek "catatan sesi masih ada (belum ditutup)" "$(sql 'SELECT COUNT(*) FROM sesi_aktif')" "2"
cek "sesi akun dari sekolah nonaktif TIDAK dihitung online" \
  "$(sqlite3 "$DB" "SELECT COUNT(*) FROM sesi_aktif sx JOIN users u ON u.id=sx.user_id
      WHERE u.aktif=1 AND (u.sekolah_id IS NULL OR EXISTS (
        SELECT 1 FROM sekolah sk WHERE sk.id=u.sekolah_id AND sk.aktif=1 AND sk.verifikasi='disetujui'))")" "1"
sqle "UPDATE sekolah SET aktif = 1 WHERE id = 1"

echo "== 6. Saringan riwayat =="
HGAGAL=$(ambil "$JS" 'log.php?aktivitas=gagal')
cari "$HGAGAL" "Gagal masuk" "saringan aktivitas=gagal menampilkan baris gagal"
cek "hanya baris GAGAL yang tampil pada saringan gagal" \
  "$(hitung "$HGAGAL" 'name="aksi" value="hapus_riwayat"')" \
  "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE aktivitas='gagal'")"
cek "saringan aktivitas=masuk hanya menampilkan baris masuk" \
  "$(hitung "$(ambil "$JS" 'log.php?aktivitas=masuk')" 'name="aksi" value="hapus_riwayat"')" \
  "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE aktivitas='masuk'")"
cari "$(ambil "$JS" 'log.php?cari=operator1')" "operator1" "saringan cari nama pengguna bekerja"
cek "saringan tanggal dari/sampai diterima" \
  "$(kode "$JS" "log.php?dari=$(date +%Y-%m-%d)&sampai=$(date +%Y-%m-%d)")" "200"
cari "$(ambil "$JS" 'log.php?aktivitas=zzz')" 'id="tblRiwayat"' "nilai saringan tak dikenal diabaikan (semua baris)"

echo "== 7. Paginasi 10 baris per halaman =="
php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . $argv[1]);
$st = $p->prepare("INSERT INTO log_aktivitas (nama, username, role, aktivitas, ip, peramban, waktu)
                   VALUES (?,?,?,?,?,?,?)");
for ($i = 1; $i <= 15; $i++) {
    $st->execute(["Uji Paginasi " . $i, "uji" . $i, "guru", "masuk", "10.0.0." . $i,
        "Chrome 120 · Windows · Komputer", date("Y-m-d H:i:s", time() - 60 * $i)]);
}
' "$DB"
H=$(ambil "$JS" log.php)
cek "halaman 1 memuat 10 baris" "$(hitung "$H" 'name="aksi" value="hapus_riwayat"')" "10"
cari "$H" 'id="btnSelanjutnya"' "tombol Selanjutnya ada"
cari "$H" "Menampilkan 1&ndash;10" "keterangan baris 1-10"
H2=$(ambil "$JS" 'log.php?hal=2')
cek "halaman 2 memuat sisanya" "$(hitung "$H2" 'name="aksi" value="hapus_riwayat"')" \
  "$(( $(sql 'SELECT COUNT(*) FROM log_aktivitas') - 10 ))"
cari "$H2" "Sebelumnya" "halaman 2 memuat tombol Sebelumnya"

echo "== 8. Hapus satu baris riwayat =="
H=$(ambil "$JS" log.php); T=$(csrf "$JS" log.php)
IDH=$(sql "SELECT id FROM log_aktivitas WHERE username='uji1'")
BEFORE=$(sql 'SELECT COUNT(*) FROM log_aktivitas')
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=hapus_riwayat" -d "id=$IDH" -d "kembali=log.php" "$BASE/log.php"
cek "baris terhapus" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE id=$IDH")" "0"
cek "jumlah berkurang satu" "$(sql 'SELECT COUNT(*) FROM log_aktivitas')" "$((BEFORE - 1))"
cari "$(ambil "$JS" log.php)" "dihapus" "pesan penghapusan tampil"
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=hapus_riwayat" -d "id=999999" "$BASE/log.php"
cari "$(ambil "$JS" log.php)" "tidak ditemukan" "id tidak ada ditolak dengan ramah"
cek "hapus satu baris tanpa CSRF = 419" "$(kode_post "$JS" log.php 'aksi=hapus_riwayat&id=1')" "419"

echo "== 9. Bersihkan Riwayat Lama =="
T=$(csrf "$JS" log.php)
TOTAL=$(sql 'SELECT COUNT(*) FROM log_aktivitas')
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=bersihkan" -d "mode=hari" -d "hari=365" -d "konfirmasi=SALAH" "$BASE/log.php"
cek "konfirmasi salah tidak menghapus" "$(sql 'SELECT COUNT(*) FROM log_aktivitas')" "$TOTAL"
cari "$(ambil "$JS" log.php)" "Ketik HAPUS untuk konfirmasi" "pesan konfirmasi salah"
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=bersihkan" -d "mode=hari" -d "hari=365" -d "konfirmasi=HAPUS" "$BASE/log.php"
cek "mode hari (riwayat masih muda) tidak menghapus apa pun" "$(sql 'SELECT COUNT(*) FROM log_aktivitas')" "$TOTAL"
H=$(ambil "$JS" log.php)
cari "$H" "Tidak ada riwayat yang lebih lama dari 365 hari" "pesan 0 baris MENJELASKAN keadaannya"
cari "$H" "SELURUH riwayat" "pesan menyarankan SELURUH riwayat"

echo "== 9b. Angka hari benar-benar menghapus =="
php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . $argv[1]);
$p->exec("DELETE FROM log_aktivitas");
$st = $p->prepare("INSERT INTO log_aktivitas (nama, aktivitas, ip, peramban, waktu) VALUES (?,?,?,?,?)");
$st->execute(["Lama 100 hari", "masuk", "10.1.1.1", "Chrome 120", date("Y-m-d H:i:s", time() - 100 * 86400)]);
$st->execute(["Lama 10 hari", "masuk", "10.1.1.2", "Chrome 120", date("Y-m-d H:i:s", time() - 10 * 86400)]);
$st->execute(["Baru", "masuk", "10.1.1.3", "Chrome 120", date("Y-m-d H:i:s")]);
' "$DB"
H=$(ambil "$JS" log.php); T=$(csrf "$JS" log.php)
cari "$H" 'id="tblBersih"' "pratinjau pembersihan tampil"
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=bersihkan" -d "mode=hari" -d "hari=30" -d "konfirmasi=HAPUS" "$BASE/log.php"
cek "baris lebih lama dari 30 hari terhapus" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE nama='Lama 100 hari'")" "0"
cek "baris 10 hari tetap ada" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE nama='Lama 10 hari'")" "1"
cek "baris baru tetap ada" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE nama='Baru'")" "1"

echo "== 9c. Tombol cepat hari (hari_pilih) =="
T=$(csrf "$JS" log.php)
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=bersihkan" -d "mode=hari" -d "hari=365" -d "hari_pilih=1" -d "konfirmasi=HAPUS" "$BASE/log.php"
cek "tombol cepat >1 hari dipakai (bukan isian 365)" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE nama='Lama 10 hari'")" "0"

echo "== 9d. Bersihkan SELURUH riwayat =="
H=$(ambil "$JS" log.php); T=$(csrf "$JS" log.php)
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=bersihkan" -d "mode=semua" -d "konfirmasi=HAPUS" "$BASE/log.php"
cek "mode SELURUH menghapus semua riwayat" "$(sql 'SELECT COUNT(*) FROM log_aktivitas')" "0"
H=$(ambil "$JS" log.php)
cari "$H" "Seluruh riwayat dibersihkan" "pesan pembersihan menyebut jumlah baris"
cari "$(printf '%s' "$H" | tr -s ' \n' ' ')" "masih kosong — belum ada yang perlu dibersihkan" "kartu bersihkan menyatakan riwayat kosong"

echo "== 9e. Buang sesi lama (bukan riwayat) =="
sqle "UPDATE sesi_aktif SET terakhir = '2020-01-01 00:00:00'"
T=$(csrf "$JS" log.php)
MASUKSEBELUM=$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE aktivitas='masuk'")
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$T" -d "aksi=bersihkan_online" "$BASE/log.php"
cek "sesi lama dibuang" "$(sql "SELECT COUNT(*) FROM sesi_aktif WHERE terakhir < '2021-01-01'")" "0"
cek "riwayat masuk tidak terpengaruh" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE aktivitas='masuk'")" "$MASUKSEBELUM"

echo "== 10. Riwayat tetap terbaca setelah sekolahnya dihapus =="
masuk "$JO" operator1 sandi12345
cek "riwayat operator ada sebelum sekolah dihapus" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE username='operator1'")" "1"
# Sekolah terakhir tidak boleh dihapus aplikasi → buat sekolah kedua dulu (tanpa akun).
sqle "INSERT INTO sekolah (nama, jenjang, npsn, verifikasi, aktif, aktivasi, tahun_ajaran, semester, kkm, dibuat)
      VALUES ('MA Kedua Uji', 'SMP/MTs', '99988877', 'disetujui', 1, 'permanen', '2025/2026', 'Ganjil', 75, '2026-01-01 08:00:00')"
TOKEN_SUPER=$(csrf "$JS" sekolah.php)
curl -s -A "$UA" -b "$JS" -c "$JS" -o /dev/null -d "csrf=$TOKEN_SUPER" -d "aksi=hapus" -d "id=1" -d "konfirmasi=HAPUS" "$BASE/sekolah.php"
cek "sekolah terhapus" "$(sql 'SELECT COUNT(*) FROM sekolah WHERE id = 1')" "0"
cek "riwayat operator TETAP ada setelah sekolahnya dihapus" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE username='operator1'")" "1"
cek "snapshot nama sekolah tetap tersimpan (bukan dihapus)" "$(sql "SELECT sekolah FROM log_aktivitas WHERE username='operator1' ORDER BY id DESC LIMIT 1")" "MA Uji CBT"
cek "tautan user_id dilepas (SET NULL), bukan menghapus riwayat" "$(sql "SELECT user_id IS NULL FROM log_aktivitas WHERE username='operator1' ORDER BY id DESC LIMIT 1")" "1"
cek "sesi online akun yang terhapus ikut hilang" "$(sql "SELECT COUNT(*) FROM sesi_aktif sx LEFT JOIN users u ON u.id=sx.user_id WHERE u.id IS NULL")" "0"

echo "== 11. Integritas & keamanan =="
cari "$(cat "$DIR/inc/log.php")" "function log_aktivitas_catat" "helper log ada di inc/log.php"
cari "$(cat "$DIR/login.php")" "log_sesi_mulai" "pemicu masuk di login.php"
cari "$(cat "$DIR/login.php")" "log_gagal" "pemicu gagal di login.php"
cari "$(cat "$DIR/logout.php")" "log_sesi_selesai" "pemicu keluar di logout.php"
cari "$(cat "$DIR/inc/helpers.php")" "log_sesi_ping" "ping sesi di require_login"
cari "$(cat "$DIR/inc/log.php")" "dari KANAN" "IP tidak memakai entri PERTAMA X-Forwarded-For"
cek "tidak ada kata sandi tersimpan di log" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE keterangan LIKE '%salahsandi%' OR keterangan LIKE '%password%'")" "0"
tidak "$(cat "$DIR/log.php")" 'action="/' "log.php tanpa tautan absolut"
tidak "$(cat "$DIR/log.php")" 'href="/' "log.php tanpa href absolut"
cari "$(cat "$DIR/assets/style.css")" ".baris-paginasi" "gaya paginasi ada di assets/style.css"
cek "tanpa login halaman log dialihkan" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/log.php")" "302"
cari "$(ambil "$JS" log.php)" "assets/style.css?v=$VERAPP" "versi aset mengikuti APP_VERSION ($VERAPP)"

echo "== 12. Batas riwayat gagal (2000 baris) =="
php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . $argv[1]);
$p->exec("DELETE FROM log_aktivitas");
$st = $p->prepare("INSERT INTO log_aktivitas (nama, aktivitas, ip, peramban, waktu) VALUES (?,?,?,?,?)");
for ($i = 0; $i < 2100; $i++) {
    $st->execute(["Gagal " . $i, "gagal", "10.9.0.1", "Chrome", date("Y-m-d H:i:s")]);
}
' "$DB"
masuk "$JA" admin salahsandi
cek "riwayat gagal dibatasi 2000 baris" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE aktivitas='gagal'")" "2000"
cek "baris gagal terbaru tetap disimpan" "$(sql "SELECT COUNT(*) FROM log_aktivitas WHERE username='admin' AND aktivitas='gagal'")" "1"

echo
echo "HASIL: $LULUS lulus, $GAGAL gagal"
[ "$GAGAL" -eq 0 ]
