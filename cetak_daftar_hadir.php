<?php
/**
 * DAFTAR HADIR PESERTA UJIAN (A4 potrait) — akun Admin Operator.
 *
 * Permintaan pemilik: *"Pada akun operator CBT tambahkan fitur untuk mencetak Daftar hadir ujian
 * (berisi tanda tangan peserta, Operator dan pengawas)."*
 *
 * Keputusan pemilik atas pertanyaan perencanaan:
 *  - isi daftar = **SEMUA siswa pada kelas sasaran ujian**, termasuk yang belum/tidak mengerjakan
 *    (sumber: `ujian_peserta()` — jangan menghitung sendiri di halaman);
 *  - **Nama Pengawas DIKETIK saat akan mencetak** dan TIDAK disimpan (dikirim lewat `?pengawas=`
 *    dari kotak isian pada bilah alat, jadi setiap ujian/tiap kali cetak boleh berbeda);
 *  - keluaran **cetak / simpan PDF saja** (tanpa unduhan Word).
 *
 * Nama Operator diambil dari akun operator yang sedang mencetak (server-side, bukan isian).
 * Tanda tangan peserta dibubuhkan pada kolom Tanda Tangan yang sengaja dibuat tinggi.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';
require_once __DIR__ . '/inc/cetak.php';

require_operator();

$id = (int) ($_GET['id'] ?? 0);
$uj = ujian_by_id($id);           // sudah dibatasi sekolah_id (anti-IDOR)
if (!$uj) {
    flash('Ujian tidak ditemukan.', 'err');
    redirect('jadwal_token.php');
}

$pengawas = teks($_GET['pengawas'] ?? '', 80);
$auto = ($_GET['auto'] ?? '') === '1';
$operator = (string) (current_user()['nama'] ?? '');
$peserta = ujian_peserta($id);
$jd = ujian_jadwal_teks($uj);
$kelasNama = array_map(fn($k) => kelas_nama((int) $k), ujian_kelas_ids($id));
$mapel = mapel_nama((int) ($uj['mapel_id'] ?? 0));
$kota = setting('kecamatan') !== '' ? setting('kecamatan') . ', ' . tanggal_cetak() : tanggal_cetak();
?><!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Daftar Hadir Peserta Ujian - <?= e((string) $uj['judul']) ?></title>
<link rel="stylesheet" href="assets/style.css?v=<?= e(APP_VERSION) ?>">
<style>
/* Lembar ini A4 POTRAIT — @page ditulis di halaman ini sendiri (style.css memakai landscape
   untuk lembar laporan nilai), supaya PDF tidak jatuh ke ukuran lain. */
@page{size:A4 portrait;margin:12mm}
/* Kolom tanda tangan peserta dibuat tinggi agar nyaman ditandatangani. */
table.dh-tbl td.tt{height:11mm}
table.dh-tbl td.nama-peserta{font-weight:600}
.dh-toolbar-form{display:flex;align-items:center;gap:8px;flex-wrap:wrap}
.dh-toolbar-form label{font-size:.78rem;color:#4b5563}
.dh-toolbar-form input[type=text]{padding:6px 10px;border:1px solid #cbd5e1;border-radius:8px;
  font-size:.82rem;min-width:220px;font-family:inherit;background:#fff}
.dh-ket{font-size:.76rem;margin:8px 0 0;color:#111}
.ttd-tanggal{text-align:right;font-size:.82rem;margin:18px 0 0}
@media print{
  html,body{min-height:0 !important;height:auto}
  table.dh-tbl td.tt{height:12mm}
  thead{display:table-header-group}
  /* Blok tanda tangan tidak boleh terbelah ke halaman berikutnya. */
  .sheet-foot{break-inside:avoid;page-break-inside:avoid}
}
</style>
</head>
<body>
<div class="sheet-toolbar">
  <button class="btn btn-utama" onclick="window.print()">Cetak / Simpan PDF</button>
  <form class="dh-toolbar-form" method="get" action="cetak_daftar_hadir.php">
    <input type="hidden" name="id" value="<?= (int) $id ?>">
    <label for="pengawas">Nama Pengawas</label>
    <input type="text" id="pengawas" name="pengawas" value="<?= e($pengawas) ?>" maxlength="80"
           placeholder="Ketik nama pengawas ujian">
    <button class="btn" type="submit">Tampilkan</button>
  </form>
  <a class="btn" href="cetak_berita_acara.php?id=<?= (int) $id ?>&amp;pengawas=<?= e(urlencode($pengawas)) ?>"
     target="_blank">Berita Acara</a>
  <a class="btn" href="jadwal_token.php">Kembali</a>
</div>

<div class="sheet">
  <?php kop_cetak('Daftar Hadir Peserta Ujian',
      ['Tahun Ajaran ' . setting('tahun_ajaran', '-') . ' · Semester ' . setting('semester', '-')]); ?>
  <div class="sheet-meta">
    <span>Nama Ujian: <b><?= e((string) $uj['judul']) ?></b></span>
    <span>Mata Pelajaran: <b><?= e($mapel) ?></b></span>
    <span>Jenis Ujian: <?= e((string) $uj['jenis_ujian']) ?></span>
    <span>Kelas: <?= e($kelasNama ? implode(', ', $kelasNama) : '-') ?></span>
    <span>Hari/Tanggal: <b><?= e($jd['hari'] . ', ' . $jd['tanggal']) ?></b></span>
    <?php // v1.33.0: jam dicetak pada ZONA UJIAN + labelnya (WIB/WITA/WIT). ?>
    <span>Waktu: <?= e($jd['jam']) ?> <?= e($jd['zona']) ?></span>
    <span>Jumlah Peserta: <b><?= count($peserta) ?></b></span>
  </div>

  <table class="sheet-tbl dh-tbl">
    <thead><tr>
      <th style="width:34px">No</th>
      <th style="width:110px">NIS</th>
      <th>Nama Peserta</th>
      <th style="width:90px">Kelas</th>
      <th style="width:150px">Tanda Tangan</th>
    </tr></thead>
    <tbody>
    <?php foreach ($peserta as $i => $r): ?>
      <tr>
        <td class="tengah"><?= $i + 1 ?></td>
        <td><?= e((string) ($r['nis'] !== '' && $r['nis'] !== null ? $r['nis'] : '-')) ?></td>
        <td class="nama-peserta"><?= e((string) $r['nama']) ?></td>
        <td><?= e((string) ($r['kelas'] !== '' ? $r['kelas'] : '-')) ?></td>
        <td class="tt"></td>
      </tr>
    <?php endforeach; ?>
    <?php if (!$peserta): ?>
      <tr><td colspan="5" class="tengah">Belum ada siswa aktif pada kelas sasaran ujian ini.
        Pilih kelas sasaran pada halaman Ujian &amp; Soal lebih dahulu.</td></tr>
    <?php endif; ?>
    </tbody>
  </table>

  <?php // Jumlah peserta ditulis sebagai kalimat (bukan baris <tfoot>) karena <tfoot> diulang pada
        // setiap halaman cetak sehingga angkanya terbaca seperti jumlah per halaman. ?>
  <p class="dh-ket">
    <b>Jumlah peserta: <?= count($peserta) ?> siswa.</b>
    Peserta membubuhkan tanda tangan pada kolom <b>Tanda Tangan</b> sebelum mengerjakan soal.
    Daftar ini memuat <b>seluruh siswa</b> pada kelas sasaran ujian, termasuk yang berhalangan hadir.
  </p>

  <div class="ttd-tanggal"><?= e($kota) ?></div>
  <div class="sheet-foot">
    <div class="sheet-sign">
      <div>Operator</div>
      <div class="space"></div>
      <div class="nama"><?= e($operator !== '' ? $operator : '................................') ?></div>
    </div>
    <div class="sheet-sign">
      <div>Pengawas Ujian</div>
      <div class="space"></div>
      <div class="nama"><?= e($pengawas !== '' ? $pengawas : '................................') ?></div>
    </div>
  </div>
</div>
<script>if (<?= $auto ? 'true' : 'false' ?>) { window.print(); }</script>
</body>
</html>
