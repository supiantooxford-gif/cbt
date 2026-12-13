#!/usr/bin/env bash
# =====================================================================================
# Uji TAMPILAN fitur PAS FOTO SISWA DARI e-GURU pada Kartu Peserta Ujian (Playwright)
# CBT v1.38.0 — permintaan pemilik: *"Pada yang ditandai warna merah tambahkan fitur
# tambahkan pas foto. Pas foto diambil dari pas foto siswa yang diunggah di akun e-Guru
# masing-masing lembaga."*
#
# Memakai SALINAN aplikasi + basis data CBT & e-GURU kecil di /tmp (data asli tidak disentuh).
#   bash check_cbt_pasfoto_ui.sh
# =====================================================================================
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_pasfoto_ui
EGDIR=/tmp/cbt_pasfoto_ui_eguru
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8961 8975); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then PORT=$p; break; fi
    exec 3<&- 2>/dev/null || true
  done
fi
BASE="http://127.0.0.1:$PORT"

echo "== Menyiapkan salinan aplikasi di $KERJA =="
rm -rf "$KERJA" "$EGDIR"; mkdir -p "$KERJA" "$EGDIR"
cp -r "$DIR"/. "$KERJA"/
rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
EGDB="$EGDIR/eguru_uji.sqlite"
EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_eguru_uji.php" >/dev/null
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null

# Pas foto (PNG 3:4) yang berperan sebagai "pas foto yang diunggah di akun e-GURU".
python3 - "$KERJA/assets/pasfoto-eguru-1.png" "$KERJA/assets/pasfoto-eguru-2.png" <<'PY'
import struct, sys, zlib
def png(w, h, warna):
    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    isi = b''.join(b'\x00' + bytes(warna) * w for _ in range(h))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(isi)) + chunk(b'IEND', b''))
open(sys.argv[1], 'wb').write(png(90, 120, (62, 151, 172)))
open(sys.argv[2], 'wb').write(png(90, 120, (246, 206, 67)))
PY

EGURU_DB_FILE="$EGDB" php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_pasfoto_ui.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

# Dua siswa e-GURU diberi pas foto (URL absolut ke berkas contoh pada server uji).
# Siswa kedua pada fixture CBT memiliki NIS S-002 (Nur Aisyah), jadi pasangan e-GURU-nya diberi
# NIS yang sama supaya DUA kartu benar-benar berfoto (pencocokan tetap lewat NIS lebih dahulu).
DB="$EGDB" BASE_UJI="$BASE" php -d extension=pdo -d extension=pdo_sqlite -r '
$p = new PDO("sqlite:" . getenv("DB"));
$b = getenv("BASE_UJI");
$st = $p->prepare("UPDATE siswa SET foto = ? WHERE nis = ?");
$st->execute([$b . "/assets/pasfoto-eguru-1.png", "S-001"]);
$u = $p->prepare("UPDATE siswa SET foto = ?, nis = ? WHERE nis = ?");
$u->execute([$b . "/assets/pasfoto-eguru-2.png", "S-002", "2401001"]);'

# Siapkan sandi siswa lewat antarmuka (syarat membuka lembar kartu ujian).
OP=/tmp/cbt_pasfoto_ui_op.jar; rm -f "$OP"
csrf(){ curl -s -b "$OP" -c "$OP" "$BASE/$1" \
  | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//'; }
T=$(csrf login.php)
curl -s -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d 'username=operator1' -d 'password=sandi12345' "$BASE/login.php"
T=$(csrf siswa.php)
curl -s -L -b "$OP" -c "$OP" -o /dev/null -d "csrf=$T" -d 'aksi=sandi_siap' -d 'mode=acak' \
  -d 'lingkup=semua' -d 'konfirmasi=SETUJUI' "$BASE/siswa.php"

gagal=0
BASE_URL="$BASE" JAR="$OP" node "$DIR/check_cbt_pasfoto_ui.js" || gagal=1
grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_pasfoto_ui.log | head -5 || true
exit "$gagal"
