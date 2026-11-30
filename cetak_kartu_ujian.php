<?php
/**
 * CETAK KARTU PESERTA UJIAN siswa (A4 potrait).
 *
 * Isi kartu (permintaan pemilik): **Nama, Jenis Kelamin, Kelas, Akun, Password**.
 *
 * Kata sandi TIDAK dibaca dari hash (bcrypt satu arah). Yang dicetak adalah sandi yang MASIH
 * BERLAKU menurut `sandi_siswa_terbaca()`: sandi yang baru disiapkan operator pada sesi ini, atau
 * sandi baku yang jenisnya tercatat pada `users.sandi_info` (sandi awal `siswa123` / sandi = NIS).
 *
 * v1.21.0 (permintaan pemilik): kredensial siswa bersifat PERMANEN untuk semua mata ujian, jadi
 * kartu ini dapat dicetak ulang kapan saja TANPA menetapkan sandi baru — cukup sandi baku yang
 * dipakai. Hanya siswa yang sandinya sudah diganti sendiri (tidak diketahui lagi) yang diberi
 * tanda "-" beserta penjelasan.
 *
 * v1.28.0: kartu diberi **barcode QR berisi data siswa** (nama, kelas, NIS) — lihat `inc/qr.php`.
 *
 * v1.29.0 (permintaan pemilik):
 *  1. 🚨 **TIDAK ADA KARTU YANG TERPOTONG SAAT DICETAK.** Dulu SEMUA kartu berada dalam satu wadah
 *     `.ku-sheet` (setinggi perkalian jumlah kartu), sehingga pada kelas dengan lebih dari 8 siswa
 *     baris ke-5 jatuh tepat di batas halaman dan terbelah dua (terlihat pada tangkapan layar
 *     pemilik). Sekarang kartu dipecah menjadi **lembar A4 tetap** (`array_chunk` 8 kartu →
 *     `.ku-lembar` 210 × 296 mm + `page-break-after`), jadi batas halaman SELALU jatuh di antara
 *     dua lembar — mustahil membelah kartu.
 *  2. DESAIN diganti mengikuti contoh baru yang diunggah: pita **biru navy** + gelombang biru muda
 *     di tepi atas & bawah, logo + nama lembaga + judul besar "KARTU PESERTA UJIAN" + subjudul
 *     semester/tahun ajaran, **foto bulat**, dan isian **label : nilai bergaris titik-titik**.
 *     ISINYA tetap sama (Nama, Jenis Kelamin, Kelas, Akun, Password) + barcode QR.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';
require_once __DIR__ . '/inc/cetak.php';
require_once __DIR__ . '/inc/qr.php';   // pembuat barcode QR data siswa — v1.28.0

require_operator();

/** Kartu per lembar A4 potrait: 2 kolom × 4 baris = 8 kartu (90 × 62 mm). */
const KARTU_PER_LEMBAR = 8;

$fKelas = (int) ($_GET['kelas'] ?? 0);
$cari = teks($_GET['cari'] ?? '', 60);
$auto = ($_GET['auto'] ?? '') === '1';

$sandiSiap = $_SESSION['sandi_siswa']['data'] ?? [];
$waktuSiap = $_SESSION['sandi_siswa']['dibuat'] ?? '';

$sql = 'SELECT sw.*, k.nama AS kelas, u.username, u.sandi_info
    FROM siswa sw LEFT JOIN kelas k ON k.id = sw.kelas_id
    LEFT JOIN users u ON u.siswa_id = sw.id AND u.sekolah_id = sw.sekolah_id
    WHERE sw.sekolah_id = ? AND sw.aktif = 1 AND sw.status = ?';
$p = [sekolah_id(), 'aktif'];
if ($fKelas > 0) { $sql .= ' AND sw.kelas_id = ?'; $p[] = $fKelas; }
if ($cari !== '') {
    $sql .= ' AND (sw.nama LIKE ? OR sw.nis LIKE ?)';
    array_push($p, '%' . $cari . '%', '%' . $cari . '%');
}
$sql .= ' ORDER BY k.urutan, k.nama, sw.nama';
$daftar = all($sql, $p);

// Sandi yang dapat dicetak: dari sesi (baru disiapkan) ATAU sandi baku menurut `sandi_info`.
$sandiCetak = [];
foreach ($daftar as $r) {
    $s = sandi_siswa_terbaca($r, $r['sandi_info'] ?? null);
    if ($s !== null && $s !== '') {
        $sandiCetak[(int) $r['id']] = $s;
    }
}
$adaSandi = count($sandiCetak);
$pakaiBaku = 0;
foreach ($daftar as $r) {
    $sid = (int) $r['id'];
    if (isset($sandiCetak[$sid]) && !isset($sandiSiap[$sid])) { $pakaiBaku++; }
}

if (!$daftar) {
    flash('Tidak ada siswa aktif pada saringan itu.', 'warn');
    redirect('siswa.php');
}
if ($adaSandi === 0) {
    flash('Kartu ujian memuat kolom Password. Tetapkan dahulu sandi siswa pada bagian '
        . '"Akun &amp; Sandi Siswa" di halaman Data Siswa — pilih bentuk "Memakai NIS siswa" '
        . 'supaya sandi bersifat permanen dan dapat dicetak ulang kapan saja.', 'warn');
    redirect('siswa.php#cardSandiSiswa');
}

/**
 * Satu baris isian kartu: `Nama        : Ahmad Fauzi` dengan garis titik-titik mengisi sisa lebar
 * (pola contoh desain pemilik).
 */
function kartu_isian(string $label, string $nilai, string $kelasNilai = ''): string
{
    $isi = $nilai !== '' ? $nilai : '-';
    return '<div class="ku-isian"><span class="ku-l">' . e($label) . '</span>'
        . '<span class="ku-p">:</span>'
        . '<span class="ku-nilai' . ($kelasNilai !== '' ? ' ' . e($kelasNilai) : '') . '">'
        . e($isi) . '</span></div>';
}

/** Huruf awal nama (1–2 huruf) untuk foto bulat bila siswa belum punya foto. */
function kartu_awalan(string $nama): string
{
    $kata = preg_split('/\s+/', trim($nama)) ?: [];
    $awal = '';
    foreach ($kata as $k) {
        if ($k === '') { continue; }
        // ⚠️ `mb_*` TIDAK SELALU tersedia di runtime (AGENTS.md §4) → pakai cadangan.
        $huruf = function_exists('mb_substr') ? mb_substr($k, 0, 1, 'UTF-8') : substr($k, 0, 1);
        $awal .= atas($huruf);
        if (panjang($awal) >= 2) { break; }
    }
    return $awal !== '' ? $awal : '?';
}

// Subjudul kepala kartu: "Semester Ganjil Tahun Ajaran 2025/2026" (dari Pengaturan).
$subKepala = 'Semester ' . setting('semester', '-') . ' Tahun Ajaran ' . setting('tahun_ajaran', '-');
$logoKartu = trim((string) setting('logo'));

// 🚨 Lembar A4 dipotong EKSPLISIT per 8 kartu — batas halaman tidak boleh membelah kartu.
$lembar = array_chunk($daftar, KARTU_PER_LEMBAR);

/** Ornamen gelombang (SVG) tepi atas kartu — biru navy + aksen biru muda. */
function kartu_gel_atas(): string
{
    return '<svg class="ku-gel ku-gel-atas" viewBox="0 0 90 9" preserveAspectRatio="none"'
        . ' aria-hidden="true" focusable="false">'
        . '<path fill="#16265c" d="M0 0h90v4.7c-15 2.7-28 .2-42-1.5C35 1.9 21 1.5 8 3.9 5 4.5 2.4 5.2 0 6Z"/>'
        . '<path fill="#a9c6e8" d="M57 0h33v3.2c-9 1.1-18 .3-26-.9L57 1.2Z"/>'
        . '<path fill="#cfe0f3" d="M0 0h19c-3.6 1.7-8.4 2.8-13.2 3.1L0 3.3Z"/>'
        . '</svg>';
}

/** Ornamen gelombang tepi bawah kartu. */
function kartu_gel_bawah(): string
{
    return '<svg class="ku-gel ku-gel-bawah" viewBox="0 0 90 9" preserveAspectRatio="none"'
        . ' aria-hidden="true" focusable="false">'
        . '<path fill="#16265c" d="M0 9V4.1c8 2.3 21 2.3 33 1.3 14-1.2 25-2.5 39-.9 6.6.9 12 1.7 18 2.6V9Z"/>'
        . '<path fill="#9fbce0" opacity=".9" d="M0 9V6.5c10 1.7 22 1.9 34 1.1 14-1 26-1.8 37-.5 6.6.8 12.4 1.3 19 1.8V9Z"/>'
        . '</svg>';
}
?><!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<title>Kartu Peserta Ujian - <?= e(setting('nama')) ?></title>
<link rel="stylesheet" href="assets/style.css?v=<?= e(APP_VERSION) ?>">
<style>
/* ==================================================================================
   KARTU PESERTA UJIAN — v1.29.0
   Desain: pita biru navy + gelombang biru muda (atas & bawah), logo + nama lembaga,
   judul besar "KARTU PESERTA UJIAN", subjudul semester/tahun ajaran, FOTO BULAT,
   isian "label : nilai" bergaris titik-titik, dan barcode QR data siswa di kanan bawah.
   Ukuran TETAP 90 x 62 mm — 8 kartu per lembar A4 potrait.
   🚨 Setiap lembar (`.ku-lembar`) berukuran A4 TETAP dengan `page-break-after`, jadi
   batas halaman selalu jatuh DI ANTARA dua lembar — kartu tidak pernah terbelah.
   ================================================================================== */
.ku-sheet{background:#eef1f6;padding:0 0 1px;overflow-x:auto;-webkit-overflow-scrolling:touch}

/* ---- satu lembar A4 (8 kartu) ---- */
.ku-lembar{width:210mm;height:296mm;box-sizing:border-box;padding:12mm 12mm 8mm;margin:0 auto 8mm;
  display:grid;grid-template-columns:repeat(2,90mm);grid-template-rows:repeat(4,62mm);
  gap:3mm 4mm;justify-content:center;align-content:start;background:#fff;
  box-shadow:0 2px 10px rgba(20,35,70,.16);
  break-inside:avoid;page-break-inside:avoid;page-break-after:always;overflow:hidden}
.ku-lembar:last-child{page-break-after:auto;margin-bottom:0}

/* ---- kartu ---- */
.ku-kartu{position:relative;width:90mm;height:62mm;background:#fff;border:.25mm solid #cbd8ea;
  border-radius:2.6mm;overflow:hidden;display:block;font-family:inherit}
.ku-gel{position:absolute;left:0;width:100%;height:9mm;pointer-events:none;z-index:0}
.ku-gel-atas{top:0}
.ku-gel-bawah{bottom:0}

.ku-dalam{position:relative;z-index:2;display:flex;flex-direction:column;height:100%;
  padding:1mm 3mm 1mm}

/* ---- kepala: logo + nama lembaga + judul + subjudul ---- */
.ku-kepala{flex:0 0 auto;display:flex;align-items:center;gap:2mm;margin-top:6.2mm}
.ku-logo{flex:0 0 auto;width:8.4mm;height:8.4mm;object-fit:contain}
.ku-logo-kosong{display:none}
.ku-kepala-teks{flex:1;min-width:0;line-height:1.06}
.ku-sekolah{display:block;font-size:5.1pt;font-weight:700;color:#16265c;letter-spacing:.01em;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ku-judul-kartu{display:block;font-size:8.6pt;font-weight:800;color:#16265c;letter-spacing:-.01em;
  line-height:1.08;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ku-sub{display:block;font-size:4.9pt;color:#3c4a68;margin-top:.3mm;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis}

/* ---- badan: foto BULAT (kiri) + isian (kanan) ---- */
.ku-badan{flex:0 0 auto;display:flex;align-items:flex-start;gap:2.8mm;margin-top:1.2mm}
.ku-foto{flex:0 0 20mm;width:20mm;height:20mm;border-radius:50%;overflow:hidden;background:#eef3fb;
  border:.55mm solid #16265c;display:flex;align-items:center;justify-content:center;
  box-shadow:0 0 0 .5mm #cfe0f3}
.ku-foto img{width:100%;height:100%;object-fit:cover;display:block}
.ku-foto-awal{font-size:13pt;font-weight:800;color:#16265c;letter-spacing:.03em}
.ku-kolom{flex:1;min-width:0;display:flex;flex-direction:column;gap:.55mm}
.ku-isian{display:flex;align-items:baseline;font-size:6.1pt;line-height:1.05;height:4.5mm;
  flex:0 0 auto}
.ku-isian .ku-l{flex:0 0 15.5mm;color:#22314f;white-space:nowrap}
.ku-isian .ku-p{flex:0 0 2.6mm;color:#22314f}
.ku-isian .ku-nilai{flex:1;min-width:0;font-weight:700;color:#0f1c3a;
  border-bottom:.25mm dotted #2a4276;padding:0 1mm .15mm;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ku-isian .ku-nilai.ku-sandi{font-family:ui-monospace,Menlo,Consolas,monospace;letter-spacing:.05em;
  background:#eaf1fb;border:.2mm solid #b9cbe6;border-radius:1mm;padding:0 .9mm;font-weight:800}
.ku-isian .ku-nilai.ku-kosong{color:#b3261e;font-weight:600}

/* ---- kaki: catatan + barcode QR data siswa ---- */
.ku-kaki{flex:0 0 auto;margin-top:auto;display:flex;align-items:flex-end;gap:2mm;
  padding:0 0 1.2mm}
.ku-catatan{flex:1;min-width:0;font-size:4.5pt;color:#22314f;line-height:1.25;
  background:rgba(255,255,255,.94);border:.2mm solid #dbe4f2;border-radius:1mm;
  padding:.7mm 1.2mm;margin-bottom:.4mm}
.ku-qr-kotak{flex:0 0 13mm;width:13mm;height:13mm;background:#fff;border:.2mm solid #cbd8ea;
  border-radius:1.4mm;padding:.3mm}
.ku-qr-kotak svg{width:100%;height:100%;display:block}

/* ---- keterangan di layar (tidak ikut tercetak) ---- */
.ku-info-cetak{max-width:210mm;margin:6mm auto;font-size:8pt;color:#22314f;background:#eaf1fb;
  border:.3mm solid #9fbce0;border-radius:2mm;padding:3mm 4mm}
@page{size:A4 portrait;margin:0}
@media print{
  .sheet-toolbar,.kaki,.sidebar,.topbar{display:none !important}
  html,body{min-height:0 !important;height:auto;margin:0;background:#fff}
  .ku-sheet{background:#fff;padding:0;overflow:visible}
  .ku-info-cetak{display:none !important}
  /* ⚠️ Di media cetak tinggi lembar dibuat OTOMATIS (bukan 296 mm): isinya hanya ±273 mm
     (9 + 4x62 + 3x3 + 7), jadi tetap muat 1 halaman A4 bahkan bila peramban menambahkan
     margin cetak sendiri (10 mm). `break-inside:avoid` menjaga satu lembar tidak pernah
     terbelah — inilah yang membuat kartu mustahil terpotong. */
  .ku-lembar{height:auto;padding:9mm 12mm 7mm;margin:0;box-shadow:none;
    break-inside:avoid;page-break-inside:avoid;page-break-after:always;break-after:page}
  .ku-lembar:last-child{page-break-after:auto;break-after:auto}
  .ku-kartu,.ku-gel,.ku-gel path,.ku-foto,.ku-isian .ku-nilai.ku-sandi{
    print-color-adjust:exact;-webkit-print-color-adjust:exact}
}
</style>
</head>
<body>
<div class="sheet-toolbar">
  <button class="btn btn-utama" onclick="window.print()">Cetak / Simpan PDF</button>
  <a class="btn" href="siswa.php#cardSandiSiswa">Kembali ke Data Siswa</a>
  <a class="btn" href="cetak_siswa.php?<?= e(http_build_query(array_filter(['kelas' => $fKelas, 'cari' => $cari]))) ?>" target="_blank">Cetak Data Siswa</a>
</div>

<div class="ku-info-cetak">
  <b><?= count($daftar) ?> kartu ujian</b> dari <?= count($daftar) ?> siswa aktif
  <?= $fKelas > 0 ? 'kelas ' . e(kelas_nama($fKelas)) : '(semua kelas)' ?>
  — <b><?= count($lembar) ?> lembar A4</b> (8 kartu per lembar, tidak ada kartu yang terpotong).
  Sandi tercetak untuk <b><?= $adaSandi ?></b> siswa
  <?php if ($pakaiBaku > 0): ?>
    (<?= $pakaiBaku ?> di antaranya memakai <b>sandi permanen</b> — dapat dicetak ulang kapan saja)
  <?php endif; ?>
  <?php if ($adaSandi < count($daftar)): ?>
    — <?= count($daftar) - $adaSandi ?> siswa sandinya sudah diganti sendiri sehingga tidak diketahui
    lagi (ditandai "-"). Atur ulang pada halaman Data Siswa bagian "Akun &amp; Sandi Siswa" bila
    sandinya perlu dibagikan kembali.
  <?php endif; ?>.
  <?= $waktuSiap !== '' ? 'Sandi disiapkan ' . e(waktu_id($waktuSiap)) . '.' : '' ?>
  Kredensial ini berlaku untuk <b>semua mata ujian</b>; yang berbeda tiap ujian hanya tokennya.
  Barcode QR pada tiap kartu berisi <b>data siswa</b> (nama, kelas, NIS) — dapat dipindai kamera HP.
</div>

<div class="ku-sheet">
<?php foreach ($lembar as $li => $isiLembar): ?>
  <section class="ku-lembar" data-lembar="<?= $li + 1 ?>" aria-label="Lembar <?= $li + 1 ?>">
    <?php foreach ($isiLembar as $r):
        $sid = (int) $r['id'];
        $sandi = $sandiCetak[$sid] ?? '';
        $jk = $r['jenis_kelamin'] === 'P' ? 'Perempuan'
            : ($r['jenis_kelamin'] === 'L' ? 'Laki-laki' : '-');
        $foto = trim((string) ($r['foto'] ?? ''));
        // Isi barcode: DATA SISWA (bukan alamat). Sengaja TANPA kata sandi — sandi hanya tercetak
        // sebagai teks pada kartu, tidak dibawa di dalam kode yang mudah disalin orang lain.
        $qrIsi = 'Nama: ' . (string) $r['nama'] . "\n"
            . 'Kelas: ' . ((string) ($r['kelas'] ?: '-')) . "\n"
            . 'NIS: ' . ((string) ($r['nis'] ?: ($r['nisn'] ?: '-')));
        $qrSvg = qr_svg($qrIsi, 'ku-qr', 'Kode QR data siswa ' . (string) $r['nama'], 4);
    ?>
    <div class="ku-kartu">
      <?= kartu_gel_atas() ?>
      <?= kartu_gel_bawah() ?>
      <div class="ku-dalam">
        <div class="ku-kepala">
          <?php if ($logoKartu !== ''): ?>
            <img class="ku-logo" src="<?= e($logoKartu) ?>" alt="Logo <?= e(setting('nama')) ?>">
          <?php endif; ?>
          <div class="ku-kepala-teks">
            <span class="ku-sekolah" title="<?= e(setting('nama')) ?>"><?= e(setting('nama')) ?></span>
            <b class="ku-judul-kartu">KARTU PESERTA UJIAN</b>
            <span class="ku-sub"><?= e($subKepala) ?></span>
          </div>
        </div>
        <div class="ku-badan">
          <div class="ku-foto">
            <?php if ($foto !== '' && !preg_match('#^(javascript|data):#i', $foto)): ?>
              <img src="<?= e($foto) ?>" alt="Foto <?= e((string) $r['nama']) ?>">
            <?php else: ?>
              <span class="ku-foto-awal"><?= e(kartu_awalan((string) $r['nama'])) ?></span>
            <?php endif; ?>
          </div>
          <div class="ku-kolom">
            <?= kartu_isian('Nama', (string) $r['nama']) ?>
            <?= kartu_isian('Jenis Kelamin', $jk) ?>
            <?= kartu_isian('Kelas', (string) ($r['kelas'] ?: '-')) ?>
            <?= kartu_isian('Akun', (string) ($r['username'] ?: '-')) ?>
            <?php if ($sandi !== ''): ?>
              <?= kartu_isian('Password', $sandi, 'ku-sandi') ?>
            <?php else: ?>
              <?= kartu_isian('Password', 'belum diketahui', 'ku-kosong') ?>
            <?php endif; ?>
          </div>
        </div>
        <div class="ku-kaki">
          <div class="ku-catatan">
            Bawa kartu ini saat mengerjakan ujian.<br>
            Jangan berikan kata sandi kepada orang lain.
          </div>
          <div class="ku-qr-kotak"><?= $qrSvg ?></div>
        </div>
      </div>
    </div>
    <?php endforeach; ?>
  </section>
<?php endforeach; ?>
</div>
<script>if (<?= $auto ? 'true' : 'false' ?>) { window.print(); }</script>
</body>
</html>
