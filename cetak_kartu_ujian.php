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
 *  2. DESAIN diganti mengikuti contoh yang diunggah pemilik.
 *
 * v1.36.0 (permintaan pemilik — contoh desain baru diunggah): *"Desain kartu ujian buat seperti
 * contoh tapi isi tetap sama seperti sekarang (jangan dirubah). Hanya desain kartu yang dirubah
 * seperti contoh."* Keputusan pemilik pada pertanyaan lanjutan:
 *  - **tetap 8 kartu per lembar A4 potrait (90 × 62 mm)** — desain contoh DIPERKECIL, hemat kertas;
 *  - **warna PERSIS contoh**: pita **kuning `#F6CE43`** (segi miring di kiri) + **tosca `#3E97AC`**,
 *    judul kartu tosca `#2C8299`;
 *  - pita kanan atas tetap berbunyi **"Semester … Tahun Ajaran …"** (bukan "Ujian Akhir Semester").
 * Bentuk baru: pita kuning-tosca di tepi ATAS & BAWAH, logo + nama lembaga + alamat pada bagian
 * kuning, baris semester/tahun ajaran (putih) pada bagian tosca, **foto persegi bersudut bulat
 * berbingkai tosca**, judul besar "KARTU PESERTA UJIAN" tosca, dan isian **label : nilai** dengan
 * garis bawah **padat**. ISINYA tetap sama (Nama, Jenis Kelamin, Kelas, Akun, Password) + barcode QR.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';
require_once __DIR__ . '/inc/cetak.php';
require_once __DIR__ . '/inc/qr.php';   // pembuat barcode QR data siswa — v1.28.0
require_once __DIR__ . '/inc/eguru.php'; // pas foto siswa dari e-GURU — v1.38.0

require_operator();

/** Kartu per lembar A4 potrait: 2 kolom × 4 baris = 8 kartu (90 × 62 mm). */
const KARTU_PER_LEMBAR = 8;

// ---------------------------------------------------------------- AMBIL PAS FOTO DARI e-GURU
// v1.38.0 — permintaan pemilik (kotak merah pada bilah atas lembar kartu): *"tambahkan fitur
// tambahkan pas foto. Pas foto diambil dari pas foto siswa yang diunggah di akun e-Guru
// masing-masing lembaga."* Tombol di bilah atas menjalankan `eguru_pasfoto_tarik()` untuk
// sekolah dalam konteks, lalu halaman ini dimuat ulang supaya foto langsung terlihat pada
// kartu. Satu sumber aturan ada di `inc/eguru.php` — jangan menyalin logikanya di halaman.
$saringGet = array_filter([
    'kelas' => (int) ($_GET['kelas'] ?? 0) > 0 ? (int) $_GET['kelas'] : '',
    'cari'  => teks($_GET['cari'] ?? '', 60),
], static fn($v) => $v !== '' && $v !== 0);
$saringQs = http_build_query($saringGet);

if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['aksi'] ?? '') === 'foto') {
    csrf_guard();
    $foto = eguru_pasfoto_tarik(sekolah_id());
    if (!empty($foto['galat'])) {
        flash('Pas foto tidak dapat diambil: ' . (string) $foto['galat'], 'err');
    } elseif ((int) $foto['diperbarui'] > 0) {
        flash((int) $foto['diperbarui'] . ' pas foto siswa diperbarui dari e-GURU ('
            . (string) $foto['lembaga'] . ').', 'ok');
    } else {
        $ket = (int) $foto['foto_eguru'] . ' siswa di e-GURU sudah punya pas foto';
        if ((int) $foto['sama'] > 0) {
            $ket .= ', ' . (int) $foto['sama'] . ' di antaranya sudah sama dengan data CBT';
        }
        if ((int) $foto['tanpa_pasangan'] > 0) {
            $ket .= '; ' . (int) $foto['tanpa_pasangan'] . ' siswa berfoto belum punya pasangan di CBT';
        }
        if ((int) $foto['foto_eguru'] === 0) {
            $ket = 'Belum ada siswa di e-GURU lembaga ini yang mengunggah pas foto';
        }
        flash('Tidak ada pas foto baru — ' . $ket
            . '. Pas foto diunggah pada akun e-GURU masing-masing lembaga (Data Siswa).', 'warn');
    }
    redirect('cetak_kartu_ujian.php' . ($saringQs !== '' ? '?' . $saringQs : ''));
}

$notices = flash_take();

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
 * Satu baris isian kartu: `Nama        : Ahmad Fauzi` dengan garis bawah padat mengisi sisa lebar
 * (pola contoh desain pemilik v1.36.0).
 */
function kartu_isian(string $label, string $nilai, string $kelasNilai = ''): string
{
    $isi = $nilai !== '' ? $nilai : '-';
    return '<div class="ku-isian"><span class="ku-l">' . e($label) . '</span>'
        . '<span class="ku-p">:</span>'
        . '<span class="ku-nilai' . ($kelasNilai !== '' ? ' ' . e($kelasNilai) : '') . '">'
        . e($isi) . '</span></div>';
}

/** Huruf awal nama (1–2 huruf) untuk kotak foto bila siswa belum punya foto. */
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
// Baris kecil di bawah nama lembaga (bagian kuning) — alamat lembaga; bila kosong memakai NPSN
// (pola contoh desain pemilik yang mencantumkan alamat di bawah nama lembaga).
$alamatKartu = trim((string) setting('alamat', ''));
if ($alamatKartu === '') {
    $npsnKartu = trim((string) setting('npsn', ''));
    $alamatKartu = $npsnKartu !== '' ? 'NPSN ' . $npsnKartu : '';
}

// 🚨 Lembar A4 dipotong EKSPLISIT per 8 kartu — batas halaman tidak boleh membelah kartu.
$lembar = array_chunk($daftar, KARTU_PER_LEMBAR);

// Keadaan pas foto (v1.38.0): berapa kartu yang sudah memakai pas foto siswa dari e-GURU dan
// berapa yang masih memakai huruf awal nama. Hanya untuk keterangan di layar — tidak tercetak.
$kartuBerfoto = 0;
foreach ($daftar as $r) {
    if (eguru_pasfoto_url($r['foto'] ?? null) !== null) {
        $kartuBerfoto++;
    }
}
$kartuTanpaFoto = count($daftar) - $kartuBerfoto;
?><!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<title>Kartu Peserta Ujian - <?= e(setting('nama')) ?></title>
<link rel="stylesheet" href="assets/style.css?v=<?= e(APP_VERSION) ?>">
<style>
/* ==================================================================================
   KARTU PESERTA UJIAN — v1.36.0
   Desain mengikuti contoh yang diunggah pemilik (diperkecil ke 90 x 62 mm):
     - pita KUNING (#F6CE43, bersegi miring di kiri) + TOSCA (#3E97AC) di tepi ATAS & BAWAH;
     - logo + nama lembaga + alamat pada bagian kuning, "Semester ... Tahun Ajaran ..."
       (putih) pada bagian tosca;
     - FOTO persegi bersudut bulat berbingkai tosca + barcode QR data siswa di bawahnya;
     - judul besar "KARTU PESERTA UJIAN" berwarna TOSCA;
     - isian "label : nilai" dengan garis bawah PADAT.
   Ukuran TETAP 90 x 62 mm — 8 kartu per lembar A4 potrait (keputusan pemilik).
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

/* ---- pita kuning + tosca (atas & bawah) ---- */
.ku-pita{position:absolute;left:0;right:0;pointer-events:none;z-index:0;background:#3E97AC}
.ku-pita-atas{top:0;height:9mm}
.ku-pita-bawah{bottom:0;height:4.8mm}
/* bagian kuning bersegi miring (pola contoh pemilik) */
.ku-pita::before{content:'';position:absolute;top:0;bottom:0;left:0;background:#F6CE43}
.ku-pita-atas::before{width:66%;clip-path:polygon(0 0,84% 0,100% 100%,0 100%)}
.ku-pita-bawah::before{width:34%;clip-path:polygon(0 0,100% 0,88% 100%,0 100%)}

.ku-dalam{position:relative;z-index:2;display:flex;flex-direction:column;height:100%}

/* ---- kepala: logo + nama lembaga + alamat (kuning), semester/tahun ajaran (tosca) ---- */
.ku-kepala{flex:0 0 9mm;display:flex;align-items:center;gap:1.5mm;padding:0 3mm;overflow:hidden}
.ku-logo{flex:0 0 auto;width:7.4mm;height:7.4mm;object-fit:contain}
.ku-logo-kosong{display:none}
.ku-kepala-teks{flex:0 1 auto;min-width:0;max-width:40mm;line-height:1.1}
.ku-sekolah{display:block;font-size:5.4pt;font-weight:800;color:#14263f;letter-spacing:.005em;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ku-alamat{display:block;font-size:4pt;color:#33475e;margin-top:.15mm;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ku-kepala-ujian{flex:0 1 auto;max-width:46%;margin-left:auto;font-size:4.4pt;color:#fff;
  text-align:right;line-height:1.16;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}

/* ---- badan: foto + QR (kiri), judul + isian (kanan) ---- */
.ku-badan{flex:1;min-height:0;display:flex;align-items:flex-start;gap:2.8mm;padding:1.6mm 3mm 5.6mm}
.ku-kiri{flex:0 0 21mm;display:flex;flex-direction:column;height:100%}
.ku-foto{flex:0 0 auto;width:21mm;height:29mm;border-radius:2.2mm;overflow:hidden;background:#eef3f6;
  border:.85mm solid #3E97AC;display:flex;align-items:center;justify-content:center}
.ku-foto img{width:100%;height:100%;object-fit:cover;display:block}
.ku-foto-awal{font-size:13pt;font-weight:800;color:#3E97AC;letter-spacing:.03em}
.ku-qr-kotak{flex:0 0 auto;width:12mm;height:12mm;margin-top:auto;background:#fff;
  border:.2mm solid #d7e2e8;border-radius:1mm;padding:.25mm}
.ku-qr-kotak svg{width:100%;height:100%;display:block}
.ku-kanan{flex:1;min-width:0;display:flex;flex-direction:column;padding-top:.4mm}
.ku-judul-kartu{display:block;font-size:9pt;font-weight:800;color:#2C8299;letter-spacing:.03em;
  line-height:1.02;margin-bottom:1.2mm;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ku-isian{display:flex;align-items:baseline;font-size:6.3pt;line-height:1.05;height:7.1mm;
  flex:0 0 auto}
.ku-isian .ku-l{flex:0 0 16.5mm;color:#14263f;white-space:nowrap;overflow:hidden;
  text-overflow:ellipsis}
.ku-isian .ku-p{flex:0 0 2.6mm;color:#14263f}
.ku-isian .ku-nilai{flex:1;min-width:0;font-weight:700;color:#0d1a2c;
  border-bottom:.28mm solid #16263c;padding:0 .9mm .4mm;
  white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ku-isian .ku-nilai.ku-sandi{font-family:ui-monospace,Menlo,Consolas,monospace;letter-spacing:.05em;
  font-weight:800;color:#1d6b80;background:#e8f3f6;border-radius:.8mm}
.ku-isian .ku-nilai.ku-kosong{color:#b3261e;font-weight:600}

/* ---- catatan kecil di bawah isian (isi tetap seperti sebelumnya) ---- */
.ku-catatan{margin-top:auto;font-size:3.8pt;color:#4a5a6b;line-height:1.3;background:#fff;
  padding-top:.4mm}

/* ---- keterangan di layar (tidak ikut tercetak) ---- */
/* v1.38.0: tombol "Ambil Pas Foto dari e-GURU" ada di bilah atas (kotak merah pada
   tangkapan layar pemilik) + kotak pemberitahuan hasilnya. */
.sheet-toolbar form{margin:0;display:inline-flex}
.ku-notice{max-width:210mm;margin:5mm auto 0;font-size:8pt;border-radius:2mm;padding:2.6mm 4mm;
  border:.3mm solid #9fbce0;background:#eaf1fb;color:#22314f}
.ku-notice-ok{border-color:#8fce9f;background:#eaf8ee;color:#14532d}
.ku-notice-warn{border-color:#e8c56a;background:#fdf6e3;color:#5a4207}
.ku-notice-err{border-color:#e79a94;background:#fdecea;color:#7a1d16}
.ku-info-cetak{max-width:210mm;margin:6mm auto;font-size:8pt;color:#22314f;background:#eaf1fb;
  border:.3mm solid #9fbce0;border-radius:2mm;padding:3mm 4mm}
@page{size:A4 portrait;margin:0}
@media print{
  .sheet-toolbar,.kaki,.sidebar,.topbar{display:none !important}
  html,body{min-height:0 !important;height:auto;margin:0;background:#fff}
  .ku-sheet{background:#fff;padding:0;overflow:visible}
  .ku-info-cetak,.ku-notice{display:none !important}
  /* ⚠️ Di media cetak tinggi lembar dibuat OTOMATIS (bukan 296 mm): isinya hanya ±273 mm
     (9 + 4x62 + 3x3 + 7), jadi tetap muat 1 halaman A4 bahkan bila peramban menambahkan
     margin cetak sendiri (10 mm). `break-inside:avoid` menjaga satu lembar tidak pernah
     terbelah — inilah yang membuat kartu mustahil terpotong. */
  .ku-lembar{height:auto;padding:9mm 12mm 7mm;margin:0;box-shadow:none;
    break-inside:avoid;page-break-inside:avoid;page-break-after:always;break-after:page}
  .ku-lembar:last-child{page-break-after:auto;break-after:auto}
  .ku-kartu,.ku-pita,.ku-pita::before,.ku-foto,.ku-isian .ku-nilai.ku-sandi{
    print-color-adjust:exact;-webkit-print-color-adjust:exact}
}
</style>
</head>
<body>
<div class="sheet-toolbar">
  <button class="btn btn-utama" onclick="window.print()">Cetak / Simpan PDF</button>
  <a class="btn" href="siswa.php#cardSandiSiswa">Kembali ke Data Siswa</a>
  <a class="btn" href="cetak_siswa.php?<?= e(http_build_query(array_filter(['kelas' => $fKelas, 'cari' => $cari]))) ?>" target="_blank">Cetak Data Siswa</a>
  <?php // v1.38.0 — kotak merah pada tangkapan layar pemilik: tombol pas foto pada bilah atas.
        // Pas foto diambil dari akun e-GURU masing-masing lembaga (sumber tunggal, tidak
        // diunggah ulang di CBT). `onsubmit` inline karena lembar ini tidak memuat app.js. ?>
  <form method="post" id="formPasFoto"
        onsubmit="return confirm('Ambil pas foto siswa dari akun e-GURU lembaga ini sekarang? Foto yang sudah ada akan diperbarui bila berbeda.')">
    <?= csrf_field() ?>
    <input type="hidden" name="aksi" value="foto">
    <button class="btn btn-utama" type="submit" id="btnPasFoto"
            title="Salin pas foto siswa dari akun e-GURU lembaga ini ke kartu peserta ujian">
      <?= ikon('foto', 15) ?> Ambil Pas Foto dari e-GURU
    </button>
  </form>
</div>

<?php foreach ($notices as $n):
    $tipe = (string) ($n['tipe'] ?? 'ok');
    $kelasN = in_array($tipe, ['ok', 'warn', 'err'], true) ? $tipe : 'ok'; ?>
  <div class="ku-notice ku-notice-<?= e($kelasN) ?>" id="notifPasFoto" role="status"><?= e((string) $n['pesan']) ?></div>
<?php endforeach; ?>

<div class="ku-info-cetak">
  <b><?= count($daftar) ?> kartu ujian</b> dari <?= count($daftar) ?> siswa aktif
  <?= $fKelas > 0 ? 'kelas ' . e(kelas_nama($fKelas)) : '(semua kelas)' ?>
  — <b><?= count($lembar) ?> lembar A4</b> (8 kartu per lembar, tidak ada kartu yang terpotong).
  Pas foto: <b><?= $kartuBerfoto ?></b> kartu memakai pas foto siswa dari e-GURU
  <?php if ($kartuTanpaFoto > 0): ?>
    — <b><?= $kartuTanpaFoto ?></b> kartu masih memakai huruf awal nama karena siswanya belum
    mengunggah pas foto pada akun e-GURU lembaga ini. Unggah/Tarik pas foto di e-GURU
    (Data Siswa → Tambah/Ubah Data Siswa), lalu tekan tombol <b>Ambil Pas Foto dari e-GURU</b>.
  <?php endif; ?>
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
      <span class="ku-pita ku-pita-atas" aria-hidden="true"></span>
      <span class="ku-pita ku-pita-bawah" aria-hidden="true"></span>
      <div class="ku-dalam">
        <div class="ku-kepala">
          <?php if ($logoKartu !== ''): ?>
            <img class="ku-logo" src="<?= e($logoKartu) ?>" alt="Logo <?= e(setting('nama')) ?>">
          <?php else: ?>
            <span class="ku-logo-kosong" aria-hidden="true"></span>
          <?php endif; ?>
          <div class="ku-kepala-teks">
            <span class="ku-sekolah" title="<?= e(setting('nama')) ?>"><?= e(setting('nama')) ?></span>
            <?php if ($alamatKartu !== ''): ?>
              <span class="ku-alamat" title="<?= e($alamatKartu) ?>"><?= e($alamatKartu) ?></span>
            <?php endif; ?>
          </div>
          <span class="ku-kepala-ujian" title="<?= e($subKepala) ?>"><?= e($subKepala) ?></span>
        </div>
        <div class="ku-badan">
          <div class="ku-kiri">
            <div class="ku-foto">
              <?php if ($foto !== '' && !preg_match('#^(javascript|data):#i', $foto)): ?>
                <img src="<?= e($foto) ?>" alt="Foto <?= e((string) $r['nama']) ?>">
              <?php else: ?>
                <span class="ku-foto-awal"><?= e(kartu_awalan((string) $r['nama'])) ?></span>
              <?php endif; ?>
            </div>
            <div class="ku-qr-kotak"><?= $qrSvg ?></div>
          </div>
          <div class="ku-kanan">
            <b class="ku-judul-kartu">KARTU PESERTA UJIAN</b>
            <?= kartu_isian('Nama', (string) $r['nama']) ?>
            <?= kartu_isian('Jenis Kelamin', $jk) ?>
            <?= kartu_isian('Kelas', (string) ($r['kelas'] ?: '-')) ?>
            <?= kartu_isian('Akun', (string) ($r['username'] ?: '-')) ?>
            <?php if ($sandi !== ''): ?>
              <?= kartu_isian('Password', $sandi, 'ku-sandi') ?>
            <?php else: ?>
              <?= kartu_isian('Password', 'belum diketahui', 'ku-kosong') ?>
            <?php endif; ?>
            <div class="ku-catatan">
              Bawa kartu ini saat mengerjakan ujian. Jangan berikan kata sandi kepada orang lain.
            </div>
          </div>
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
