#!/usr/bin/env bash
# =====================================================================================
# Uji fitur v1.22.0 — LEMBAR CETAK ADMINISTRASI UJIAN (akun Admin Operator):
#   A. Hak akses kedua lembar (operator boleh; guru/siswa/tamu tidak)
#   B. DAFTAR HADIR PESERTA UJIAN: memuat SELURUH siswa kelas sasaran (termasuk yang belum
#      mengerjakan), mengecualikan siswa nonaktif/lulus/kelas lain, kolom tanda tangan,
#      nama Operator dari akun, nama Pengawas DIKETIK (tidak disimpan)
#   C. BERITA ACARA: identitas ujian, jumlah hadir/tidak hadir, tanda tangan Pengawas,
#      Operator, dan Kepala Sekolah/Madrasah (nama + NIP dari Identitas & Pengaturan)
#   D. Anti-IDOR (ujian sekolah lain) + token ujian tidak ikut tercetak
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
  for _p in $(seq 8720 8759); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_dh_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

  cat > "$KERJA/_siap_dh.php" <<'PHP'
<?php
// Menyiapkan bahan uji Daftar Hadir & Berita Acara pada SALINAN basis data di /tmp.
require __DIR__ . '/inc/init.php';
$now = date('Y-m-d H:i:s');
$sid = (int) val('SELECT id FROM sekolah ORDER BY id LIMIT 1', [], 0);
$kelasId = function (string $nama, int $urutan) use ($sid, $now): int {
    $ada = one('SELECT id FROM kelas WHERE sekolah_id = ? AND nama = ?', [$sid, $nama]);
    if (!$ada) {
        q('INSERT INTO kelas (sekolah_id, nama, tingkat, urutan, dibuat) VALUES (?,?,?,?,?)',
            [$sid, $nama, '7', $urutan, $now]);
        $ada = one('SELECT id FROM kelas WHERE sekolah_id = ? AND nama = ?', [$sid, $nama]);
    }
    return (int) $ada['id'];
};
$kA = $kelasId('VII-A', 10);
$kB = $kelasId('VII-B', 20);
$kC = $kelasId('VII-C', 30);       // BUKAN kelas sasaran ujian
$tambah = function (string $nis, string $nama, int $kelas, int $aktif, string $status) use ($sid, $now): int {
    $ada = one('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, $nis]);
    if ($ada) { return (int) $ada['id']; }
    q('INSERT INTO siswa (sekolah_id, nis, nisn, nama, jenis_kelamin, kelas_id, aktif, status, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?)',
        [$sid, $nis, '00' . $nis, $nama, 'L', $kelas, $aktif, $status, $now]);
    return (int) db()->lastInsertId();
};
$tambah('DH-003', 'Cahya Peserta A', $kA, 1, 'aktif');   // tampil
$tambah('DH-004', 'Dodi Nonaktif', $kA, 0, 'aktif');     // TIDAK tampil (aktif = 0)
$tambah('DH-005', 'Eka Sudah Lulus', $kA, 1, 'lulus');   // TIDAK tampil (status lulus)
$tambah('DH-006', 'Fajar Peserta B', $kB, 1, 'aktif');   // tampil (VII-B kelas sasaran)
$tambah('DH-007', 'Gita Kelas Lain', $kC, 1, 'aktif');   // TIDAK tampil (kelas bukan sasaran)

$ujianId = (int) val('SELECT id FROM ujian WHERE sekolah_id = ? ORDER BY id LIMIT 1', [$sid], 0);
// Jadwal tetap: Sabtu, 14 Maret 2026 pukul 09:00 - 10:00
q('UPDATE ujian SET mulai = ?, selesai = ?, token = ?, jenis_ujian = ? WHERE id = ?',
    ['2026-03-14 09:00:00', '2026-03-14 10:00:00', 'TOKDH1', 'Penilaian Akhir Semester', $ujianId]);
// Satu siswa sudah mengerjakan (hadir); sisanya belum masuk sama sekali.
$sw1 = (int) val('SELECT id FROM siswa WHERE sekolah_id = ? AND nis = ?', [$sid, 'S-001'], 0);
if (!val('SELECT id FROM sesi_ujian WHERE ujian_id = ? AND siswa_id = ?', [$ujianId, $sw1])) {
    q('INSERT INTO sesi_ujian (sekolah_id, ujian_id, siswa_id, mulai, selesai, status, nilai)
       VALUES (?,?,?,?,?,?,?)',
        [$sid, $ujianId, $sw1, $now, $now, 'dikumpulkan', 100]);
}
// Sekolah lain + ujiannya (uji anti-IDOR)
if (!val('SELECT id FROM sekolah WHERE nama = ?', ['MA Sekolah Lain'])) {
    q('INSERT INTO sekolah (nama, jenjang, verifikasi, aktif, tahun_ajaran, semester, kkm, aktivasi, dibuat)
       VALUES (?,?,?,?,?,?,?,?,?)',
        ['MA Sekolah Lain', 'SMP/MTs', 'disetujui', 1, '2025/2026', 'Ganjil', 75, 'permanen', $now]);
}
$sid2 = (int) val('SELECT id FROM sekolah WHERE nama = ?', ['MA Sekolah Lain'], 0);
if (!val('SELECT id FROM ujian WHERE sekolah_id = ?', [$sid2])) {
    q('INSERT INTO ujian (sekolah_id, judul, jenis_ujian, durasi, status, dibuat, diubah)
       VALUES (?,?,?,?,?,?,?)',
        [$sid2, 'Ujian Sekolah Lain', 'Ulangan Harian', 60, 'aktif', $now, $now]);
}
echo "bahan uji siap: ujian=$ujianId sekolah_lain=$sid2\n";
PHP
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/_siap_dh.php"
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_dh_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  LOG="/tmp/cbt_dh_srv_$$.log"
  bersihkan(){ [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$KERJA"; }
  trap bersihkan EXIT
else
  DB="${CBT_DB:-$DIR/data/cbt.sqlite}"
  LOG="${CBT_LOG:-/dev/null}"
fi

ok(){ LULUS=$((LULUS+1)); printf '  ok   %s\n' "$1"; }
no(){ GAGAL=$((GAGAL+1)); printf '  GAGAL %s\n' "$1"; }
cek(){ if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (dapat: $2, harap: $3)"; fi; }
cari(){ if printf '%s' "$1" | grep -q -- "$2"; then ok "$3"; else no "$3"; fi; }
tidakk(){ if printf '%s' "$1" | grep -q -- "$2"; then no "$3"; else ok "$3"; fi; }
hitung(){ printf '%s' "$1" | grep -o -- "$2" | wc -l | tr -d ' '; }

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

UJ=$(php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:'"$DB"'");
echo (int)$p->query("SELECT id FROM ujian WHERE sekolah_id=1 ORDER BY id LIMIT 1")->fetchColumn();')
UJ2=$(php -d extension=pdo -d extension=pdo_sqlite -r '
$p=new PDO("sqlite:'"$DB"'");
$s=(int)$p->query("SELECT id FROM sekolah WHERE nama=\"MA Sekolah Lain\" LIMIT 1")->fetchColumn();
echo (int)$p->query("SELECT id FROM ujian WHERE sekolah_id=$s LIMIT 1")->fetchColumn();')
[ -n "$UJ" ] || { echo "Ujian uji tidak ditemukan"; exit 1; }
[ "${UJ2:-0}" -gt 0 ] || { echo "Ujian sekolah lain untuk uji anti-IDOR tidak siap"; exit 1; }

echo "== A. Hak akses =="
H=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/cetak_daftar_hadir.php?id=$UJ")
cek "belum masuk: daftar hadir dialihkan (302)" "$H" "302"
H=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/cetak_berita_acara.php?id=$UJ")
cek "belum masuk: berita acara dialihkan (302)" "$H" "302"

GURU=/tmp/cbt_dh_guru.jar
masuk "$GURU" ahmad guru123
H=$(curl -s -b "$GURU" -o /dev/null -w '%{http_code}' "$BASE/cetak_daftar_hadir.php?id=$UJ")
cek "guru tidak boleh mencetak daftar hadir (403)" "$H" "403"
H=$(curl -s -b "$GURU" -o /dev/null -w '%{http_code}' "$BASE/cetak_berita_acara.php?id=$UJ")
cek "guru tidak boleh mencetak berita acara (403)" "$H" "403"

SW=/tmp/cbt_dh_siswa.jar
masuk "$SW" siswa1 siswa123
H=$(curl -s -b "$SW" -o /dev/null -w '%{http_code}' "$BASE/cetak_daftar_hadir.php?id=$UJ")
cek "siswa tidak boleh mencetak daftar hadir (403)" "$H" "403"

OP=/tmp/cbt_dh_op.jar
masuk "$OP" operator1 sandi12345
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/cetak_daftar_hadir.php?id=$UJ")
cek "operator dapat membuka daftar hadir (200)" "$H" "200"

echo "== B. Daftar hadir peserta ujian =="
DH=$(curl -s -b "$OP" "$BASE/cetak_daftar_hadir.php?id=$UJ&pengawas=Budi%20Santoso%2C%20S.Pd")
cari "$DH" "Daftar Hadir Peserta Ujian" "judul lembar daftar hadir"
cari "$DH" "size:A4 portrait" "ukuran halaman A4 potrait"
for k in "No" "NIS" "Nama Peserta" "Kelas" "Tanda Tangan"; do
  cari "$DH" "$k" "kolom \"$k\" ada"
done
cari "$DH" "MA Uji CBT" "kop memuat nama sekolah"
cari "$DH" "Sabtu, 14 Maret 2026" "hari/tanggal dari jadwal ujian"
cari "$DH" "09:00 - 10:00" "waktu ujian dari jadwal"
cari "$DH" "Penilaian Akhir Semester" "jenis ujian tercetak"
# SELURUH siswa kelas sasaran (VII-A & VII-B) — termasuk yang belum mengerjakan
for n in "Rizki Pratama" "Nur Aisyah" "Cahya Peserta A" "Fajar Peserta B"; do
  cari "$DH" "$n" "peserta \"$n\" tercantum"
done
tidakk "$DH" "Dodi Nonaktif" "siswa nonaktif tidak tercantum"
tidakk "$DH" "Eka Sudah Lulus" "siswa berstatus lulus tidak tercantum"
tidakk "$DH" "Gita Kelas Lain" "siswa kelas bukan sasaran tidak tercantum"
cek "jumlah baris peserta = 4" "$(hitung "$DH" 'class="nama-peserta"')" "4"
cek "kolom tanda tangan dibuat untuk tiap peserta" "$(hitung "$DH" 'class="tt"')" "4"
cari "$DH" "Jumlah peserta: 4 siswa" "jumlah peserta ditulis pada keterangan bawah tabel"
cari "$DH" "Operator Uji" "nama Operator diambil dari akun operator"
cari "$DH" "Budi Santoso, S.Pd" "nama Pengawas yang diketik tercetak"
cari "$DH" ">Pengawas Ujian<" "blok tanda tangan Pengawas Ujian"
cari "$DH" ">Operator<" "blok tanda tangan Operator"
tidakk "$DH" "Kepala Sekolah/Madrasah" "daftar hadir TIDAK memuat tanda tangan kepala"

# Pengawas diketik ulang -> nama berbeda, dan tidak tersimpan (kosong kembali bila tanpa isian)
DH2=$(curl -s -b "$OP" "$BASE/cetak_daftar_hadir.php?id=$UJ&pengawas=Siti%20Rahma")
cari "$DH2" "Siti Rahma" "nama pengawas kedua tercetak"
tidakk "$DH2" "Budi Santoso" "nama pengawas sebelumnya tidak tertinggal (tidak disimpan)"
DH3=$(curl -s -b "$OP" "$BASE/cetak_daftar_hadir.php?id=$UJ")
cari "$DH3" "................................" "tanpa isian: tanda tangan pengawas berupa titik-titik"

# Isian berbahaya harus lolos escaping (bukan HTML mentah)
DHX=$(curl -s -b "$OP" "$BASE/cetak_daftar_hadir.php?id=$UJ&pengawas=%3Cscript%3Ealert(1)%3C%2Fscript%3E")
cari "$DHX" "&lt;script&gt;alert(1)&lt;/script&gt;" "nama pengawas di-escape (aman XSS)"
tidakk "$DHX" "<script>alert(1)</script>" "tidak ada HTML mentah dari isian pengawas"

echo "== C. Berita acara ujian =="
BA=$(curl -s -b "$OP" "$BASE/cetak_berita_acara.php?id=$UJ&pengawas=Budi%20Santoso%2C%20S.Pd")
cari "$BA" "Berita Acara Pelaksanaan Ujian" "judul lembar berita acara"
cari "$BA" "size:A4 portrait" "ukuran halaman A4 potrait"
cari "$BA" "Pada hari ini" "kalimat pembuka berita acara"
cari "$BA" "Sabtu" "hari pelaksanaan"
cari "$BA" "bulan <b>Maret</b>" "bulan pelaksanaan"
cari "$BA" "tahun <b>2026</b>" "tahun pelaksanaan"
cari "$BA" "pukul <b>09:00</b>" "jam mulai pelaksanaan"
cari "$BA" "pukul <b>10:00</b>" "jam selesai pelaksanaan"
cari "$BA" "MA Uji CBT" "nama sekolah pada kalimat berita acara"
for n in "Rizki Pratama" "Nur Aisyah"; do :; done
cari "$BA" "Peserta Seharusnya" "baris peserta seharusnya"
cari "$BA" ">4 siswa<" "jumlah peserta seharusnya = 4"
cari "$BA" ">1 siswa<" "jumlah hadir = 1 (yang punya sesi ujian)"
cari "$BA" ">3 siswa<" "jumlah tidak hadir = 3"
cari "$BA" "diikuti oleh <b>1</b> peserta dari <b>4</b> siswa" "kalimat jumlah hadir"
cari "$BA" "Ahmad Fauzi, S.Pd" "guru mata pelajaran tercetak"
cari "$BA" "6 butir" "jumlah soal tercetak"
cari "$BA" "Catatan kejadian penting selama ujian" "bagian catatan kejadian"
cari "$BA" "Demikian berita acara ini dibuat dengan sebenarnya" "kalimat penutup"
cari "$BA" ">Pengawas Ujian<" "tanda tangan Pengawas"
cari "$BA" ">Operator<" "tanda tangan Operator"
cari "$BA" ">Kepala Sekolah/Madrasah<" "tanda tangan Kepala Sekolah/Madrasah"
cari "$BA" "Budi Santoso, S.Pd" "nama pengawas tercetak"
cari "$BA" "Operator Uji" "nama operator tercetak"
cari "$BA" "Kepala Uji" "nama kepala dari Identitas & Pengaturan"
cari "$BA" "NIP. 19800101" "NIP kepala tercetak"
cek "tiga blok tanda tangan" "$(hitung "$BA" 'class="sheet-sign"')" "3"
tidakk "$BA" "TOKDH1" "token ujian tidak ikut tercetak"

BA2=$(curl -s -b "$OP" "$BASE/cetak_berita_acara.php?id=$UJ&pengawas=Zainal%20Abidin")
cari "$BA2" "Zainal Abidin" "nama pengawas pada berita acara dapat berbeda tiap cetak"
tidakk "$BA2" "Budi Santoso" "nama pengawas tidak tertinggal pada cetak berikutnya"

echo "== D. Anti-IDOR & tautan pada halaman operator =="
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/cetak_daftar_hadir.php?id=$UJ2")
cek "daftar hadir ujian sekolah lain ditolak (302)" "$H" "302"
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/cetak_berita_acara.php?id=$UJ2")
cek "berita acara ujian sekolah lain ditolak (302)" "$H" "302"
H=$(curl -s -b "$OP" -o /dev/null -w '%{http_code}' "$BASE/cetak_daftar_hadir.php?id=999999")
cek "id ujian tidak ada ditolak (302)" "$H" "302"

JT=$(curl -s -b "$OP" "$BASE/jadwal_token.php")
cari "$JT" "cetak_daftar_hadir?id=$UJ" "tombol Daftar Hadir pada halaman Jadwal & Token"
cari "$JT" "cetak_berita_acara?id=$UJ" "tombol Berita Acara pada halaman Jadwal & Token"
cari "$JT" ">Daftar Hadir<" "label tombol Daftar Hadir"
cari "$JT" ">Berita Acara<" "label tombol Berita Acara"

echo "== E. Kebersihan =="
if [ -f "$LOG" ]; then
  GALEH=$(grep -icE 'PHP (Warning|Notice|Fatal error|Deprecated)|Uncaught' "$LOG" 2>/dev/null || true)
  cek "tanpa galat PHP pada log server" "${GALEH:-0}" "0"
fi
for f in cetak_daftar_hadir.php cetak_berita_acara.php jadwal_token.php inc/helpers.php; do
  if php -l "$DIR/$f" >/dev/null 2>&1; then ok "sintaks $f benar"; else no "sintaks $f salah"; fi
done
AV=$(php -r 'require "'"$DIR"'/inc/config.php"; echo APP_VERSION;' 2>/dev/null)
# Versi dibaca dari kode & hanya menuntut MINIMAL 1.22.0, sehingga kenaikan APP_VERSION pada fitur
# berikutnya (aturan pemilik) tidak membuat uji ini gagal.
if [ -n "$AV" ] && [ "$(printf '%s\n1.22.0\n' "$AV" | sort -V | head -1)" = "1.22.0" ]; then
  ok "APP_VERSION minimal 1.22.0 (dapat: $AV)"
else
  no "APP_VERSION minimal 1.22.0 (dapat: ${AV:-kosong})"
fi

echo
echo "  $LULUS lulus, $GAGAL gagal"
[ "$GAGAL" -eq 0 ] || exit 1
