<?php
/**
 * BERITA ACARA PELAKSANAAN UJIAN (A4 potrait) — akun Admin Operator.
 *
 * Permintaan pemilik: *"Tambahkan juga fitur Berita acara ujian (ditanda tangani pengawas,
 * operator, dan kepala sekolah/madrasah)."*
 *
 * Keputusan pemilik atas pertanyaan perencanaan:
 *  - **Nama Pengawas DIKETIK saat akan mencetak** dan TIDAK disimpan (dikirim lewat `?pengawas=`);
 *  - keluaran **cetak / simpan PDF saja** (tanpa unduhan Word).
 *
 * Nama **Operator** diambil dari akun operator yang mencetak, dan **Kepala Sekolah/Madrasah**
 * dari Identitas & Pengaturan (`kepala` + `nip_kepala`) — keduanya server-side, bukan isian.
 * Jumlah hadir/tidak hadir dihitung dari `ujian_peserta()` (satu sumber dengan Daftar Hadir).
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
$total = count($peserta);
$hadir = 0;
foreach ($peserta as $r) {
    if ((string) ($r['sesi_status'] ?? '') !== '') {
        $hadir++;
    }
}
$tidak = $total - $hadir;

$jd = ujian_jadwal_teks($uj);
$kelasNama = array_map(fn($k) => kelas_nama((int) $k), ujian_kelas_ids($id));
$mapel = mapel_nama((int) ($uj['mapel_id'] ?? 0));
$jumlahSoal = (int) val('SELECT COUNT(*) FROM soal WHERE ujian_id = ?', [$id], 0);
$skorMaks = ujian_skor_maks($id);
$guruNama = (int) ($uj['guru_id'] ?? 0) > 0
    ? (string) val('SELECT nama FROM guru WHERE id = ? AND sekolah_id = ?', [(int) $uj['guru_id'], sekolah_id()], '')
    : '';
$sekolahNama = setting('nama', APP_NAME);
$kota = setting('kecamatan') !== '' ? setting('kecamatan') . ', ' . tanggal_cetak() : tanggal_cetak();

// Bagian tanggal untuk kalimat "Pada hari ini ... tanggal ... bulan ... tahun ...".
$pecah = explode(' ', $jd['tanggal']);
$tglAngka = $pecah[0] ?? '-';
$tglBulan = $pecah[1] ?? '-';
$tglTahun = $pecah[2] ?? '-';
$jamMulai = $jd['jam_mulai'] !== '' ? $jd['jam_mulai'] : '.......';
$jamSelesai = $jd['jam_selesai'] !== '' ? $jd['jam_selesai'] : '.......';
?><!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Berita Acara Ujian - <?= e((string) $uj['judul']) ?></title>
<link rel="stylesheet" href="assets/style.css?v=<?= e(APP_VERSION) ?>">
<style>
/* Lembar ini A4 POTRAIT — @page ditulis di halaman ini sendiri (style.css memakai landscape
   untuk lembar laporan nilai), supaya PDF tidak jatuh ke ukuran lain. */
@page{size:A4 portrait;margin:12mm}
.ba-toolbar-form{display:flex;align-items:center;gap:8px;flex-wrap:wrap}
.ba-toolbar-form label{font-size:.78rem;color:#4b5563}
.ba-toolbar-form input[type=text]{padding:6px 10px;border:1px solid #cbd5e1;border-radius:8px;
  font-size:.82rem;min-width:220px;font-family:inherit;background:#fff}
table.ba-identitas th{text-align:left;width:34mm;background:#eef4f0}
table.ba-identitas td{width:52mm}
.ba-isi{font-size:.84rem;line-height:1.7;margin:12px 0 0;text-align:justify;text-indent:26px}
.ba-catatan{font-size:.84rem;margin:16px 0 0}
.ba-garis{margin:6px 0 0}
.ba-garis span{display:block;border-bottom:1px dotted #333;height:8mm}
.ttd-tanggal{text-align:right;font-size:.82rem;margin:18px 0 0}
@media print{
  html,body{min-height:0 !important;height:auto}
  thead{display:table-header-group}
  /* Blok tanda tangan tidak boleh terbelah ke halaman berikutnya. */
  .sheet-foot{break-inside:avoid;page-break-inside:avoid}
  table.ba-identitas tr,.ba-catatan{break-inside:avoid;page-break-inside:avoid}
}
</style>
</head>
<body>
<div class="sheet-toolbar">
  <button class="btn btn-utama" onclick="window.print()">Cetak / Simpan PDF</button>
  <form class="ba-toolbar-form" method="get" action="cetak_berita_acara.php">
    <input type="hidden" name="id" value="<?= (int) $id ?>">
    <label for="pengawas">Nama Pengawas</label>
    <input type="text" id="pengawas" name="pengawas" value="<?= e($pengawas) ?>" maxlength="80"
           placeholder="Ketik nama pengawas ujian">
    <button class="btn" type="submit">Tampilkan</button>
  </form>
  <a class="btn" href="cetak_daftar_hadir.php?id=<?= (int) $id ?>&amp;pengawas=<?= e(urlencode($pengawas)) ?>"
     target="_blank">Daftar Hadir</a>
  <a class="btn" href="jadwal_token.php">Kembali</a>
</div>

<div class="sheet">
  <?php kop_cetak('Berita Acara Pelaksanaan Ujian',
      ['Tahun Ajaran ' . setting('tahun_ajaran', '-') . ' · Semester ' . setting('semester', '-')]); ?>

  <table class="sheet-tbl ba-identitas">
    <tbody>
      <tr><th>Nama Ujian</th><td><?= e((string) $uj['judul']) ?></td>
        <th>Mata Pelajaran</th><td><?= e($mapel) ?></td></tr>
      <tr><th>Jenis Ujian</th><td><?= e((string) $uj['jenis_ujian']) ?></td>
        <th>Kelas</th><td><?= e($kelasNama ? implode(', ', $kelasNama) : '-') ?></td></tr>
      <tr><th>Hari / Tanggal</th><td><?= e($jd['hari'] . ', ' . $jd['tanggal']) ?></td>
        <th>Waktu</th><td><?= e($jd['jam']) ?></td></tr>
      <tr><th>Jumlah Soal</th><td><?= $jumlahSoal ?> butir (skor maksimal <?= r1($skorMaks) ?>)</td>
        <th>Durasi</th><td><?= (int) $uj['durasi'] ?> menit</td></tr>
      <tr><th>Peserta Seharusnya</th><td><?= $total ?> siswa</td>
        <th>Hadir</th><td><?= $hadir ?> siswa</td></tr>
      <tr><th>Tidak Hadir</th><td><?= $tidak ?> siswa</td>
        <th>Guru Mata Pelajaran</th><td><?= e($guruNama !== '' ? $guruNama : '-') ?></td></tr>
    </tbody>
  </table>

  <p class="ba-isi">Pada hari ini <b><?= e($jd['hari']) ?></b> tanggal <b><?= e($tglAngka) ?></b>
    bulan <b><?= e($tglBulan) ?></b> tahun <b><?= e($tglTahun) ?></b>, telah dilaksanakan
    <b><?= e((string) $uj['jenis_ujian']) ?></b> mata pelajaran <b><?= e($mapel) ?></b>
    untuk kelas <b><?= e($kelasNama ? implode(', ', $kelasNama) : '-') ?></b>
    di <b><?= e($sekolahNama) ?></b>, mulai pukul <b><?= e($jamMulai) ?></b> sampai dengan
    pukul <b><?= e($jamSelesai) ?></b> <?= e($jd['zona']) ?>.</p>

  <p class="ba-isi">Ujian diikuti oleh <b><?= $hadir ?></b> peserta dari <b><?= $total ?></b> siswa
    yang terdaftar pada kelas sasaran, sehingga <b><?= $tidak ?></b> siswa tidak hadir. Seluruh peserta
    mengerjakan <b><?= $jumlahSoal ?></b> butir soal dengan skor maksimal <b><?= r1($skorMaks) ?></b>.
    Ujian berlangsung <b>tertib dan lancar</b> sesuai dengan jadwal yang telah ditetapkan.</p>

  <div class="ba-catatan">
    <b>Catatan kejadian penting selama ujian:</b>
    <div class="ba-garis"><span></span><span></span><span></span></div>
  </div>

  <p class="ba-isi">Demikian berita acara ini dibuat dengan sebenarnya untuk dipergunakan
    sebagaimana mestinya.</p>

  <div class="ttd-tanggal"><?= e($kota) ?></div>
  <div class="sheet-foot">
    <div class="sheet-sign">
      <div>Pengawas Ujian</div>
      <div class="space"></div>
      <div class="nama"><?= e($pengawas !== '' ? $pengawas : '................................') ?></div>
    </div>
    <div class="sheet-sign">
      <div>Operator</div>
      <div class="space"></div>
      <div class="nama"><?= e($operator !== '' ? $operator : '................................') ?></div>
    </div>
    <div class="sheet-sign">
      <div>Kepala Sekolah/Madrasah</div>
      <div class="space"></div>
      <div class="nama"><?= e(setting('kepala', '................................')) ?></div>
      <?php if (setting('nip_kepala') !== ''): ?><div>NIP. <?= e(setting('nip_kepala')) ?></div><?php endif; ?>
    </div>
  </div>
</div>
<script>if (<?= $auto ? 'true' : 'false' ?>) { window.print(); }</script>
</body>
</html>
