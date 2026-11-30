<?php
/**
 * CETAK RAPI BANK SOAL (A4 potrait) — naskah + kunci jawaban + gambar soal.
 *
 * Bentuk naskah mengikuti contoh dokumen yang diunggah pemilik (v1.30.0) dan SAMA dengan hasil
 * unduhan Word (`bank_soal_word.php`): huruf **Times New Roman 12 pt** untuk seluruh isi
 * (baris keterangan kecil 10 pt), nomor soal menjorok rapi (indent menggantung), pilihan jawaban
 * "A./B./C." menjorok sejajar, lalu "Kunci Jawaban:" dan "Pembahasan:".
 *
 * Nomor soal dibuat oleh CSS counter (`.bs-daftar{counter-reset}` → `.bs-teks::before`), jadi
 * nomornya selalu berurutan tanpa ditulis tangan pada setiap butir.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';
require_once __DIR__ . '/inc/cetak.php';
require_once __DIR__ . '/inc/bank_soal.php';

$u = require_sekolah();
if (!is_guru() && !is_operator() && !is_super()) {
    tolak403('Halaman ini untuk akun Guru atau pengelola sekolah.');
}

$f = bank_saring();
$soal = bank_soal_list($f);
$saring = bank_label_saring($f);
$guruNama = trim((string) (guru_saya()['nama'] ?? ($u['nama'] ?? '')));
$nGambar = 0;
foreach ($soal as $s) {
    if (soal_gambar($s) !== '') { $nGambar++; }
}

// Baris mata pelajaran di bawah judul (sama dengan berkas Word).
$mapelJudul = '';
if ((int) ($f['mapel'] ?? 0) > 0) {
    $mapelJudul = mapel_nama((int) $f['mapel']);
} else {
    $unik = [];
    foreach ($soal as $s) {
        $n = trim((string) ($s['mapel'] ?? ''));
        if ($n !== '' && !in_array($n, $unik, true)) { $unik[] = $n; }
    }
    if (count($unik) === 1) { $mapelJudul = $unik[0]; }
}
if ($mapelJudul === '' || $mapelJudul === '-') {
    $mapelJudul = 'Semua Mata Pelajaran';
}
// "Mata Pelajaran: …" tidak diulang pada baris saringan (sudah menjadi baris judul).
$saringSisa = array_values(array_filter($saring, static function (string $x): bool {
    return str_starts_with($x, 'Mata Pelajaran:') === false;
}));
?><!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<title>Bank Soal - <?= e(setting('nama')) ?></title>
<link rel="stylesheet" href="assets/style.css?v=<?= e(APP_VERSION) ?>">
<style>
/* Gaya khusus lembar bank soal: Times New Roman 12 pt, A4 potrait, satu kolom. */
:root{--bs-line:#9a9a9a}
body{background:#eef2f7}
.bank-soal{
  background:#fff;color:#000;max-width:820px;margin:0 auto;padding:14mm;
  font-family:"Times New Roman",Times,serif;font-size:12pt;line-height:1.45;
}
/* kepala naskah */
.bs-judul{text-align:center;font-weight:700;text-transform:uppercase;letter-spacing:.06em;
  font-size:12pt;margin:8px 0 2px}
.bs-mapel{text-align:center;font-size:12pt;margin:0 0 2px}
.bs-sub{text-align:center;font-size:10pt;margin:0 0 2px;color:#333}
.bs-sub + .bs-sub{margin-top:0}
/* daftar soal dengan nomor otomatis (CSS counter) */
.bs-daftar{counter-reset:bsnomor;margin-top:12px}
.bs-soal{counter-increment:bsnomor;margin:0 0 14px;break-inside:avoid;page-break-inside:avoid}
.bs-ket{font-size:10pt;font-style:italic;color:#333;margin:0 0 2px}
.bs-teks{position:relative;padding-left:10mm;margin:0 0 4px;white-space:pre-wrap}
.bs-teks::before{content:counter(bsnomor) ".";position:absolute;left:0;top:0;width:9mm}
.bs-gambar{text-align:center;margin:6px 0}
.bs-gambar img{max-width:100%;max-height:60mm}
.bs-opsi{margin:0 0 1px 10mm;padding-left:7mm;text-indent:-7mm}
.bs-opsi.kunci{font-weight:700}
.bs-kunci{margin:6px 0 0 10mm}
.bs-pembahasan{margin:2px 0 0 10mm}
/* ringkasan kunci jawaban */
.bs-ringkas{margin-top:18px;break-inside:avoid;page-break-inside:avoid}
.bs-ringkas h2{font-size:12pt;text-align:center;text-transform:uppercase;letter-spacing:.05em;
  margin:0 0 6px;font-family:inherit}
table.bs-kunci-tbl{width:100%;border-collapse:collapse;table-layout:fixed}
table.bs-kunci-tbl th,table.bs-kunci-tbl td{border:1px solid var(--bs-line);padding:3px 8px;vertical-align:top;
  word-wrap:break-word}
table.bs-kunci-tbl th{background:#f0f0f0;text-align:center}
table.bs-kunci-tbl th.no,table.bs-kunci-tbl td.no{width:16mm;text-align:center}
/* tanda tangan */
.bs-ttd{margin-top:24px;display:flex;justify-content:flex-end;break-inside:avoid;page-break-inside:avoid}
.bs-ttd div{text-align:center}
.bs-ttd .ruang{height:20mm}
@page{size:A4 portrait;margin:20mm}
@media print{
  body{background:#fff}
  .sheet-toolbar{display:none !important}
  html,body{min-height:0 !important;height:auto}
  .bank-soal{padding:0;max-width:none;box-shadow:none}
}
@media (max-width:520px){
  .bank-soal{padding:10mm}
  .bs-teks{padding-left:9mm}
  .bs-opsi{margin-left:4mm;padding-left:6mm;text-indent:-6mm}
  .bs-kunci,.bs-pembahasan{margin-left:0}
}
</style>
</head>
<body>
<div class="sheet-toolbar">
  <button class="btn btn-utama" onclick="window.print()">Cetak / Simpan PDF</button>
  <a class="btn" href="bank_soal.php">Kembali ke Bank Soal</a>
  <a class="btn" href="bank_soal_word.php?<?= e(http_build_query(array_filter($f))) ?>">Unduh Word</a>
</div>

<div class="bank-soal">
  <?php kop_cetak('', ['Tahun Ajaran ' . setting('tahun_ajaran', '-')]); ?>

  <div class="bs-judul">Naskah Asesmen</div>
  <div class="bs-mapel"><?= e($mapelJudul) ?></div>
  <div class="bs-sub">
    <?= e(setting('nama')) ?><?= setting('kecamatan') !== '' ? ' | ' . e(setting('kecamatan')) : '' ?>
    | Semester <?= e(setting('semester', '-')) ?> | Tahun Ajaran <?= e(setting('tahun_ajaran', '-')) ?>
  </div>
  <div class="bs-sub">
    Jumlah soal: <b><?= count($soal) ?></b><?php if ($nGambar > 0): ?> | soal bergambar: <b><?= $nGambar ?></b><?php endif; ?>
    | Dicetak <?= e(tanggal_cetak()) ?>
    <?php if ($guruNama !== ''): ?> | Penyusun: <?= e($guruNama) ?><?php endif; ?>
  </div>
  <?php if ($saringSisa): ?>
    <div class="bs-sub">Saringan: <?= e(implode(' | ', $saringSisa)) ?></div>
  <?php endif; ?>

  <?php if (!$soal): ?>
    <p class="tengah">Tidak ada soal pada saringan yang dipilih.</p>
  <?php else: ?>
    <div class="bs-daftar">
      <?php foreach ($soal as $i => $s): ?>
        <div class="bs-soal">
          <div class="bs-ket">
            <?= e(jenis_soal_label($s['jenis'])) ?> | skor <?= e(r1($s['skor'])) ?><?php
            if (trim((string) ($s['mapel'] ?: '')) !== '') { echo ' | ' . e((string) $s['mapel']); }
            if (trim((string) ($s['guru'] ?: '')) !== '') { echo ' | ' . e((string) $s['guru']); }
            ?>
          </div>
          <div class="bs-teks"><?= e((string) $s['pertanyaan']) ?></div>
          <?php if (soal_gambar($s) !== ''): ?>
            <div class="bs-gambar"><img src="<?= e(soal_gambar($s)) ?>" alt="Gambar soal <?= $i + 1 ?>"></div>
          <?php endif; ?>

          <?php if ($s['opsi_arr']): ?>
            <?php foreach ($s['opsi_arr'] as $oi => $teks): ?>
              <?php
              $kunci = false;
              if ($s['jenis'] === 'pg') { $kunci = ((int) $s['kunci'] === $oi); }
              if ($s['jenis'] === 'pgk') { $kunci = is_array($s['kunci']) && in_array($oi, array_map('intval', $s['kunci']), true); }
              $label = huruf_opsi($oi) . '. ' . $teks;
              if ($s['jenis'] === 'bs') {
                  $nilai = is_array($s['kunci']) ? atas((string) ($s['kunci'][$oi] ?? '-')) : '-';
                  $label .= '   ( ' . $nilai . ' )';
              }
              if ($s['jenis'] === 'jodoh') {
                  $label .= '  ..............';
              }
              ?>
              <div class="bs-opsi<?= $kunci ? ' kunci' : '' ?>"><?= e((string) $label) ?></div>
            <?php endforeach; ?>
          <?php endif; ?>

          <div class="bs-kunci"><b>Kunci Jawaban:</b> <?= e(bank_kunci_teks($s)) ?></div>
          <?php if (trim((string) $s['pembahasan']) !== ''): ?>
            <div class="bs-pembahasan">Pembahasan: <?= e((string) $s['pembahasan']) ?></div>
          <?php endif; ?>
        </div>
      <?php endforeach; ?>
    </div>

    <div class="bs-ringkas">
      <h2>RINGKASAN KUNCI JAWABAN</h2>
      <table class="bs-kunci-tbl">
        <thead><tr><th class="no">No</th><th>Kunci Jawaban</th></tr></thead>
        <tbody>
        <?php foreach ($soal as $i => $s): ?>
          <tr><td class="no"><?= $i + 1 ?></td><td><?= e(bank_kunci_teks($s)) ?></td></tr>
        <?php endforeach; ?>
        </tbody>
      </table>
    </div>

    <div class="bs-ttd">
      <div>
        <div><?= e(setting('kecamatan') !== '' ? setting('kecamatan') . ', ' . tanggal_cetak() : tanggal_cetak()) ?></div>
        <div>Guru Penyusun</div>
        <div class="ruang"></div>
        <div><b><?= e($guruNama !== '' ? $guruNama : '................................') ?></b></div>
      </div>
    </div>
  <?php endif; ?>
</div>
<script>if (location.search.indexOf('auto=1') >= 0) { window.print(); }</script>
</body>
</html>
