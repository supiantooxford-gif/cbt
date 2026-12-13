#!/usr/bin/env bash
# Uji POPUP "Atur" pada halaman Jadwal Asesmen & Token — CBT v1.32.0.
# Memakai SALINAN aplikasi di /tmp (data aplikasi live tidak disentuh).
#   - Pemeriksaan berkas (markup popup, tanpa panel sempit, versi, tautan relatif)
#   - Uji tampilan & perilaku (Playwright) lewat check_cbt_atur_popup_ui.js
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"
KERJA=/tmp/cbt_atur_popup
PORT="${CBT_UI_PORT:-}"
if [ -z "$PORT" ]; then
  for p in $(seq 8971 8985); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then PORT=$p; break; fi
    exec 3<&- 2>/dev/null || true
  done
fi
BASE="http://127.0.0.1:$PORT"
lulus=0; gagal=0
ok(){ lulus=$((lulus+1)); echo "  ok   $1"; }
no(){ gagal=$((gagal+1)); echo "  GAGAL $1"; }
cek(){ if eval "$2" >/dev/null 2>&1; then ok "$1"; else no "$1"; fi; }
tidak(){ if eval "$2" >/dev/null 2>&1; then no "$1"; else ok "$1"; fi; }

echo "== 0. Pemeriksaan berkas sumber =="
cek "jadwal_token.php sintaks sah" "php -l '$DIR/jadwal_token.php'"
cek "assets/app.js sintaks sah" "node --check '$DIR/assets/app.js'"
cek "tombol Atur membuka dialog (data-atur)" "grep -q 'data-atur=\"atur' '$DIR/jadwal_token.php'"
cek "popup memakai elemen <dialog class=\"dlg-atur\">" "grep -q '<dialog class=\"dlg-atur\"' '$DIR/jadwal_token.php'"
tidak "panel sempit details.detail-aksi sudah dihapus" "grep -q 'detail-aksi' '$DIR/jadwal_token.php'"
tidak "CSS panel sempit (.detail-isi) sudah dihapus" "grep -q '\.detail-isi' '$DIR/assets/style.css'"
cek "CSS popup lebar ada (dialog.dlg-atur)" "grep -q 'dialog\.dlg-atur{' '$DIR/assets/style.css'"
cek "CSS menyetel lebar popup 700px" "grep -q 'width:min(700px,94vw)' '$DIR/assets/style.css'"
cek "CSS popup selebar layar di HP (<=560px)" "grep -q 'dialog.dlg-atur{width:100%;max-width:100%;height:100%' '$DIR/assets/style.css'"
cek "CSS isian datetime-local ikut bergaya" "grep -q 'input\[type=datetime-local\]' '$DIR/assets/style.css'"
cek "app.js memasang initAtur()" "grep -q 'initAtur();' '$DIR/assets/app.js'"
cek "app.js memakai showModal()" "grep -q 'showModal' '$DIR/assets/app.js'"
# Versi MINIMAL (bukan angka mati): setiap perbaikan wajib menaikkan APP_VERSION, jadi uji ini
# tidak boleh gagal hanya karena versi sudah naik lagi (mis. v1.33.0).
cek "APP_VERSION minimal 1.32.0" "php -r 'require \"$DIR/inc/config.php\"; exit(version_compare(APP_VERSION, \"1.32.0\", \">=\") ? 0 : 1);'"
tidak "tanpa tautan/aset berawalan garis miring" "grep -nE '(href|src)=\"/' '$DIR/jadwal_token.php'"
cek "aset layout memakai versi APP_VERSION" "grep -q 'assets/style.css?v=' '$DIR/inc/layout.php'"
cek "skema minimal v10" "php -r 'require \"$DIR/inc/db.php\"; exit((int) SCHEMA_VERSION >= 10 ? 0 : 1);'"

echo "== Menyiapkan salinan aplikasi di $KERJA =="
rm -rf "$KERJA"; mkdir -p "$KERJA"
cp -r "$DIR"/. "$KERJA"/
rm -f "$KERJA"/data/cbt.sqlite* "$KERJA"/data/.schema_ok
mkdir -p "$KERJA/data/sessions"; chmod 777 "$KERJA/data" "$KERJA/data/sessions" 2>/dev/null || true
CBT_DB_FILE="$KERJA/data/cbt.sqlite" php -d extension=pdo -d extension=pdo_sqlite "$KERJA/fixture_cbt.php" > /dev/null

php -d extension=pdo -d extension=pdo_sqlite -S "127.0.0.1:$PORT" -t "$KERJA" "$DIR/../cbt_router.php" > /tmp/cbt_atur_popup.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 25); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.4; done

echo "== 1. Uji tampilan & perilaku popup (Playwright) =="
BASE_URL="$BASE" node "$DIR/check_cbt_atur_popup_ui.js" || gagal=$((gagal+1))

echo "== 2. Log server (galat PHP) =="
if grep -qiE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_atur_popup.log; then
  grep -iE 'PHP (Warning|Notice|Fatal)|Uncaught' /tmp/cbt_atur_popup.log | head -5
  no "tanpa galat PHP pada log server"
else
  ok "tanpa galat PHP pada log server"
fi

echo
echo "== Hasil berkas: $lulus lulus, $gagal gagal =="
[ "$gagal" -eq 0 ]
