#!/usr/bin/env bash
# =====================================================================================
# Uji CBT v1.30.0 — NASKAH BANK SOAL RAPI (unduhan Word + lembar cetak)
#
# Permintaan pemilik (contoh dokumen diunggah):
#   *"Pada hasil unduh word dan Cetak rapi buat hasil unduh word dan dokumen cetak seperti contoh
#     yang diupload (Jenis huruf times new roman, ukuran 12) termasuk format numbering yang rapi"*
# Keputusan pemilik atas pertanyaan perencanaan:
#   1. nomor soal  → penomoran OTOMATIS Word (nomor menyesuaikan bila soal disisipkan/dihapus);
#   2. keterangan kecil (jenis | skor | mapel | guru) → TETAP satu baris di ATAS soal;
#   3. tabel RINGKASAN KUNCI JAWABAN di akhir dokumen → TETAP ada.
#
# Bagian uji:
#   A. versi & sintaks          D. hak akses (siswa 403, tamu 302)
#   B. unduhan Word (.docx)     E. sumber data tunggal & kerapian berkas
#   C. lembar cetak (cetak_bank_soal.php)
#
# Mode MANDIRI: salinan aplikasi + basis data uji di /tmp (data aplikasi TIDAK disentuh).
# Pemakaian: bash tests_cbt_bank_soal_rapi.sh
# =====================================================================================
set -u
BASE="${1:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"
LULUS=0; GAGAL=0

SRV_PID=""; KERJA=""
TMPD="/tmp/cbt_bsr_unduh_$$"
rm -rf "$TMPD"; mkdir -p "$TMPD"

if [ -z "$BASE" ]; then
  PORT=""
  for _p in $(seq 8760 8799); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$_p") 2>/dev/null; then PORT=$_p; break; fi
    exec 3<&- 2>/dev/null || true
  done
  [ -n "$PORT" ] || { echo "Tidak ada port bebas"; exit 1; }
  BASE="http://127.0.0.1:$PORT"
  KERJA="/tmp/cbt_bsr_$$"
  rm -rf "$KERJA"; mkdir -p "$KERJA"
  cp -r "$DIR"/. "$KERJA"/
  rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
  mkdir -p "$KERJA/data/sessions"
  chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" >/dev/null
  # Fixture tidak mengisi pembahasan; satu soal diberi pembahasan supaya terbukti ikut tercetak.
  CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite -r '
require "'"$KERJA"'/inc/init.php";
q("UPDATE soal SET pembahasan = ? WHERE id = (SELECT MIN(id) FROM soal WHERE sekolah_id = 1)",
  ["Teks naratif memakai Simple Past Tense; karena itu bentuk lampau yang tepat."]);'
  php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > "/tmp/cbt_bsr_srv_$$.log" 2>&1 &
  SRV_PID=$!
  for _i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done
  DB="$KERJA/data/cbt.sqlite"
  bersihkan(){
    [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null
    [ -n "$KERJA" ] && rm -rf "$KERJA"
    rm -rf "$TMPD"
  }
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
ambil(){ printf '%s\n' "$1" | sed -n "s/^$2=//p"; }
masuk(){  # $1 berkas cookie, $2 user, $3 sandi
  local J="$1" T
  T=$(curl -s -c "$J" "$BASE/login.php" | grep -o 'name="csrf"[^>]*value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
  curl -s -b "$J" -c "$J" -d "csrf=$T&username=$2&password=$3" "$BASE/login.php" -o /dev/null
}
hal(){ curl -s -b "$1" "$BASE/$2"; }

JG="$TMPD/guru.jar"; JS="$TMPD/siswa.jar"
masuk "$JG" ahmad guru123
masuk "$JS" siswa1 siswa123

echo "== A. VERSI & SINTAKS =="
VER=$(grep -oP "define\('APP_VERSION', '\K[0-9.]+" "$DIR/inc/config.php")
if [ "$(printf '%s\n%s\n' "1.30.0" "$VER" | sort -V | tail -1)" = "$VER" ]; then
  ok "APP_VERSION minimal 1.30.0 (dapat: $VER)"
else
  no "APP_VERSION belum dinaikkan (dapat: $VER, harap >= 1.30.0)"
fi
for f in inc/docx.php bank_soal_word.php cetak_bank_soal.php; do
  if php -l "$DIR/$f" >/dev/null 2>&1; then ok "sintaks $f sah"; else no "sintaks $f salah"; fi
done
BANK=$(hal "$JG" bank_soal.php)
cari "$BANK" "Unduh Word (.docx)" "tombol Unduh Word tetap ada di Bank Soal"
cari "$BANK" "Cetak Rapi" "tombol Cetak Rapi tetap ada di Bank Soal"
JUMLAH=$(sql "SELECT COUNT(*) FROM soal WHERE sekolah_id=1")

echo "== B. UNDUHAN WORD (.docx) =="
H=$(curl -s -b "$JG" -o "$TMPD/docx" -w '%{http_code}' "$BASE/bank_soal_word.php")
cek "unduh Word dijawab 200" "$H" "200"
cek "berkas berupa ZIP (.docx)" "$(head -c 2 "$TMPD/docx")" "PK"
HASIL=$(python3 - "$TMPD/docx" "$JUMLAH" <<'PY'
import sys, zipfile, re
path, jumlah = sys.argv[1], int(sys.argv[2])
z = zipfile.ZipFile(path)
o = {}
nama = z.namelist()
o['zip'] = 'sah' if z.testzip() is None else 'rusak'
ct = z.read('[Content_Types].xml').decode()
xml = z.read('word/document.xml').decode()
ada_num = 'word/numbering.xml' in nama
n = z.read('word/numbering.xml').decode() if ada_num else ''
ada_rels = 'word/_rels/document.xml.rels' in nama
rels = z.read('word/_rels/document.xml.rels').decode() if ada_rels else ''
o['numbering'] = 'ada' if ada_num else 'tidak'
o['rels'] = 'ada' if ada_rels else 'tidak'
o['ct_numbering'] = 'ada' if 'wordprocessingml.numbering+xml' in ct else 'tidak'
o['rel_num'] = 'ada' if ('relationships/numbering' in rels and 'numbering.xml' in rels) else 'tidak'

run = re.findall(r'<w:r>(.*?)</w:r>', xml, re.S)
dengan_teks = [r for r in run if re.search(r'<w:t[ >]', r)]
o['run'] = str(len(dengan_teks))
o['run_tanpa_tnr'] = str(len([r for r in dengan_teks if 'w:ascii="Times New Roman"' not in r]))
o['sz24'] = str(xml.count('<w:sz w:val="24"/>'))
o['sz20'] = str(xml.count('<w:sz w:val="20"/>'))
o['numfmt'] = (re.search(r'<w:numFmt w:val="([^"]+)"', n).group(1) if n else '-')
o['lvltext'] = (re.search(r'<w:lvlText w:val="([^"]+)"', n).group(1) if n else '-')

teks = [t.strip() for t in re.findall(r'<w:t[^>]*>(.*?)</w:t>', xml, re.S)]
o['judul'] = 'ada' if teks and teks[0] == 'NASKAH ASESMEN' else 'tidak'
o['mapel'] = 'ada' if len(teks) > 1 and teks[1] != '' and 'Semester' not in teks[1] else 'tidak'
o['keterangan'] = str(sum(1 for t in teks if re.search(r'^(Pilihan Ganda|Benar / Salah|Menjodohkan|Isian|Uraian)', t)))
o['keterangan_format'] = 'ada' if any('| skor ' in t for t in teks) else 'tidak'

par = re.findall(r'<w:p>(.*?)</w:p>', xml, re.S)
idx = [i for i, p in enumerate(par) if '<w:numPr>' in p]
o['soal'] = str(len(idx))
tertulis = 0
for i in idx:
    t = ''.join(re.findall(r'<w:t[^>]*>(.*?)</w:t>', par[i], re.S)).strip()
    if re.match(r'^\d+[.)]\s', t):
        tertulis += 1
o['nomor_tulisan'] = str(tertulis)
o['numid'] = ','.join(sorted(set(re.findall(r'<w:numId w:val="(\d+)"/>', xml)))) or '-'
urut = 'salah'
if idx and idx[0] > 0:
    sebelum = ''.join(re.findall(r'<w:t[^>]*>(.*?)</w:t>', par[idx[0] - 1], re.S))
    urut = 'benar' if 'skor' in sebelum else 'salah'
o['urutan_keterangan'] = urut

o['kunci'] = str(xml.count('Kunci Jawaban:'))
o['pembahasan'] = str(xml.count('Pembahasan:'))
o['ringkasan'] = 'ada' if 'RINGKASAN KUNCI JAWABAN' in xml else 'tidak'
o['tabel'] = str(len(re.findall(r'<w:tbl>', xml)))
o['baris_tabel'] = str(len(re.findall(r'<w:tr>', xml)))
m = re.search(r'<w:pgMar[^>]*w:left="(\d+)"', xml)
o['pgmar'] = m.group(1) if m else '-'
s = re.search(r'<w:pgSz w:w="(\d+)" w:h="(\d+)"', xml)
o['pgsz'] = ('%sx%s' % (s.group(1), s.group(2))) if s else '-'
o['harap_soal'] = str(jumlah)
for k, v in o.items():
    print('%s=%s' % (k.upper(), v))
PY
)
for k in ZIP NUMBERING RELS CT_NUMBERING RUN RUN_TANPA_TNR SZ24 SZ20 NUMFMT LVLTEXT REL_NUM \
         JUDUL MAPEL KETERANGAN KETERANGAN_FORMAT SOAL NUMID NOMOR_TULISAN URUTAN_KETERANGAN \
         KUNCI PEMBAHASAN RINGKASAN TABEL BARIS_TABEL PGMAR PGSZ HARAP_SOAL; do
  eval "V_$k=\$(ambil \"\$HASIL\" $k)"
done

cek "berkas .docx sehat (CRC semua entri)" "$V_ZIP" "sah"
cek "bagian word/numbering.xml ada (penomoran otomatis)" "$V_NUMBERING" "ada"
cek "bagian relasi dokumen ada" "$V_RELS" "ada"
cek "content-type numbering terdaftar" "$V_CT_NUMBERING" "ada"
cek "relasi dokumen menunjuk numbering.xml" "$V_REL_NUM" "ada"
cek "rumus penomoran desimal" "$V_NUMFMT" "decimal"
cek "pola nomor '%1.' (1. 2. 3.)" "$V_LVLTEXT" "%1."
cek "semua bagian teks memakai Times New Roman" "$V_RUN_TANPA_TNR" "0"
if [ "${V_RUN:-0}" -gt 0 ]; then ok "dokumen berisi $V_RUN bagian teks"; else no "dokumen tanpa teks"; fi
if [ "${V_SZ24:-0}" -ge "${V_HARAP_SOAL:-1}" ]; then
  ok "ukuran badan 12 pt (w:sz 24) dipakai $V_SZ24 kali"
else
  no "ukuran badan 12 pt kurang (dapat: ${V_SZ24:-0})"
fi
if [ "${V_SZ20:-0}" -ge "${V_HARAP_SOAL:-1}" ]; then
  ok "baris keterangan kecil 10 pt (w:sz 20) ada $V_SZ20 kali"
else
  no "baris keterangan 10 pt kurang (dapat: ${V_SZ20:-0})"
fi
cek "satu paragraf bernomor per soal" "$V_SOAL" "$V_HARAP_SOAL"
cek "paragraf bernomor memakai SATU numId" "$V_NUMID" "1"
cek "nomor soal TIDAK ditulis tangan (dibuat Word)" "$V_NOMOR_TULISAN" "0"
cek "baris keterangan TEPAT DI ATAS soal" "$V_URUTAN_KETERANGAN" "benar"
cek "judul naskah 'NASKAH ASESMEN'" "$V_JUDUL" "ada"
cek "baris mata pelajaran di bawah judul" "$V_MAPEL" "ada"
cek "baris keterangan kecil tiap soal" "$V_KETERANGAN" "$V_HARAP_SOAL"
cek "format keterangan 'jenis | skor ...'" "$V_KETERANGAN_FORMAT" "ada"
cek "kunci jawaban per soal" "$V_KUNCI" "$V_HARAP_SOAL"
PUNYA_BAHAS=$(sql "SELECT COUNT(*) FROM soal WHERE pembahasan IS NOT NULL AND pembahasan <> ''")
if [ "${PUNYA_BAHAS:-0}" -gt 0 ]; then
  if [ "${V_PEMBAHASAN:-0}" -ge 1 ]; then ok "pembahasan ikut tercetak ($V_PEMBAHASAN kali)"; else no "pembahasan tidak tercetak"; fi
else
  ok "tidak ada soal berpembahasan pada data uji (pemeriksaan pembahasan dilewati)"
fi
cek "tabel RINGKASAN KUNCI JAWABAN tetap ada" "$V_RINGKASAN" "ada"
cek "satu tabel (ringkasan kunci)" "$V_TABEL" "1"
if [ "${V_BARIS_TABEL:-0}" -ge "$(( ${V_HARAP_SOAL:-1} + 1 ))" ]; then
  ok "tabel ringkasan berisi kepala + baris kunci ($V_BARIS_TABEL baris)"
else
  no "tabel ringkasan kurang baris (dapat: ${V_BARIS_TABEL:-0})"
fi
cek "margin halaman 2 cm (1134 dxa)" "$V_PGMAR" "1134"
cek "ukuran halaman A4 potrait" "$V_PGSZ" "11906x16838"

echo "== C. LEMBAR CETAK (cetak_bank_soal.php) =="
CET=$(hal "$JG" cetak_bank_soal.php)
cari "$CET" 'font-family:"Times New Roman",Times,serif' "huruf lembar cetak Times New Roman"
cari "$CET" 'font-size:12pt' "ukuran badan lembar cetak 12 pt"
cari "$CET" '.bs-ket{font-size:10pt' "baris keterangan kecil 10 pt"
cari "$CET" 'counter-reset:bsnomor' "nomor soal memakai pencacah otomatis"
cari "$CET" 'counter-increment:bsnomor' "pencacah nomor bertambah tiap soal"
cari "$CET" 'content:counter(bsnomor) "\."' "nomor dicetak sebagai 'N.'"
cari "$CET" 'Naskah Asesmen' "judul naskah asesmen tampil"
cari "$CET" 'class="bs-mapel"' "baris mata pelajaran tampil"
cari "$CET" 'class="bs-ket"' "baris keterangan kecil tiap soal tampil"
cari "$CET" '| skor ' "keterangan memuat skor"
cari "$CET" '@page{size:A4 portrait' "halaman cetak A4 potrait"
cari "$CET" 'RINGKASAN KUNCI JAWABAN' "ringkasan kunci jawaban tetap ada"
cari "$CET" 'Guru Penyusun' "blok tanda tangan guru penyusun tetap ada"
cari "$CET" 'Kunci Jawaban:' "kunci jawaban per soal tercetak"
tidakk "$CET" '&middot;' "lembar cetak bebas tanda middot"
tidakk "$CET" 'src="/' "tidak ada aset berawalan garis miring"
tidakk "$CET" 'href="/' "tidak ada tautan berawalan garis miring"
cek "jumlah blok soal pada lembar cetak" "$(printf '%s' "$CET" | grep -c '<div class="bs-soal">')" "$JUMLAH"
cek "teks soal tidak diawali angka tertulis" \
  "$(printf '%s' "$CET" | grep -cE '<div class="bs-teks">[[:space:]]*[0-9]+[.)]')" "0"
cari "$CET" 'padding-left:10mm' "teks soal menjorok rapi (indent menggantung)"
cari "$CET" 'text-indent:-7mm' "pilihan A./B./C. menjorok sejajar"
cari "$CET" '.bs-soal{counter-increment' "tiap blok soal menambah nomor"
cari "$CET" 'break-inside:avoid' "soal tidak terpotong antar halaman"

echo "== D. HAK AKSES =="
cek "siswa ditolak pada unduhan Word (403)" "$(curl -s -b "$JS" -o /dev/null -w '%{http_code}' "$BASE/bank_soal_word.php")" "403"
cek "siswa ditolak pada lembar cetak (403)" "$(curl -s -b "$JS" -o /dev/null -w '%{http_code}' "$BASE/cetak_bank_soal.php")" "403"
cek "belum masuk dialihkan pada Word (302)" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/bank_soal_word.php")" "302"
cek "belum masuk dialihkan pada cetak (302)" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/cetak_bank_soal.php")" "302"

echo "== E. SUMBER DATA TUNGGAL & KERAPIAN =="
tidakk "$(cat "$DIR/bank_soal_word.php")" 'FROM soal' "Word memakai bank_soal_list() (tanpa kueri sendiri)"
tidakk "$(cat "$DIR/cetak_bank_soal.php")" 'FROM soal' "cetak memakai bank_soal_list() (tanpa kueri sendiri)"
cari "$(cat "$DIR/bank_soal_word.php")" 'bank_soal_list' "Word memakai satu sumber data bank soal"
cari "$(cat "$DIR/cetak_bank_soal.php")" 'bank_soal_list' "cetak memakai satu sumber data bank soal"
cari "$(cat "$DIR/inc/docx.php")" 'docx_font_set' "modul Word menyediakan pengaturan huruf"
cari "$(cat "$DIR/inc/docx.php")" 'Times New Roman' "huruf bawaan modul Word Times New Roman"
cari "$(cat "$DIR/bank_soal_word.php")" "docx_font_set('Times New Roman', 12, 10)" "Word meminta Times New Roman 12 pt"

echo
echo "== RINGKASAN: $LULUS lulus, $GAGAL gagal =="
[ "$GAGAL" -eq 0 ] || exit 1
