<?php
/**
 * LIHAT UJIAN — daftar peserta satu ujian (fragmen HTML untuk popup di `jadwal_token.php`).
 *
 * Permintaan pemilik (v1.33.0): *"Dibawah Atur tambahkan fitur Lihat ujian. Ketika di klik lihat
 * ujian akan menampilkan data siswa yang sementara mengerjakan ujian dengan menampilkan Nomer,
 * nama siwa, NISN, kelas, Status (sedang ujian atau selesai), pelanggaran (berapa kali membuka
 * tab lain)."*
 *
 * Halaman ini HANYA mengembalikan potongan HTML (tanpa layout aplikasi) yang dimuat oleh
 * `initPantau()` di assets/app.js ke dalam `<div id="pantauIsi">`. Dipanggil ulang setiap 15 detik
 * selama popup terbuka, jadi daftarnya selalu terbaru.
 *
 * Kolom "Pelanggaran" memakai `sesi_ujian.pelanggaran` — penghitung yang dinaikkan oleh
 * `pelanggaran.php` setiap kali siswa berpindah tab/keluar layar penuh (batasnya
 * `UJIAN_MAKS_PELANGGARAN`). Jangan menghitung ulang dari tabel lain.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';

$u = require_login();
if (!is_operator() && !is_super()) {
    tolak403('Halaman ini untuk Admin Operator sekolah.');
}
if (!current_sekolah()) {
    redirect('sekolah.php');
}

$id = (int) ($_GET['id'] ?? 0);
$uj = ujian_by_id($id); // sudah dibatasi sekolah_id (anti-IDOR)
if (!$uj) {
    http_response_code(404);
    header('Content-Type: text/html; charset=utf-8');
    echo '<div class="alert alert-err">Ujian tidak ditemukan pada sekolah/madrasah ini.</div>';
    exit;
}

// Peserta = siswa yang PUNYA sesi pada ujian ini (sudah masuk mengerjakan). Yang belum masuk
// dihitung sebagai ringkasan saja — kolom Status hanya "Sedang ujian" atau "Selesai" sesuai
// permintaan pemilik.
$baris = all(
    "SELECT su.id, su.mulai, su.selesai, su.status, su.pelanggaran, su.nilai,
            s.nama, s.nisn, k.nama AS kelas
       FROM sesi_ujian su
       JOIN siswa s ON s.id = su.siswa_id
       LEFT JOIN kelas k ON k.id = s.kelas_id
      WHERE su.ujian_id = ? AND su.sekolah_id = ?
      ORDER BY (CASE WHEN su.status = 'mengerjakan' AND (su.selesai IS NULL OR su.selesai = '')
                     THEN 0 ELSE 1 END),
               s.nama",
    [$id, sekolah_id()]
);

$sedang = 0;
$selesai = 0;
foreach ($baris as $b) {
    if (sesi_sedang_ujian($b)) {
        $sedang++;
    } else {
        $selesai++;
    }
}
$peserta = count(ujian_peserta($id)); // seluruh siswa kelas sasaran
$belum = max(0, $peserta - count($baris));
$batas = (int) UJIAN_MAKS_PELANGGARAN;

header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
?>
<div class="pantau-ringkas">
  <span class="pil pil-ok">Sedang ujian: <?= $sedang ?></span>
  <span class="pil pil-mut">Selesai: <?= $selesai ?></span>
  <span class="pil pil-info">Peserta: <?= $peserta ?></span>
  <?php if ($belum > 0): ?>
    <span class="pil pil-warn">Belum masuk: <?= $belum ?></span>
  <?php endif; ?>
</div>

<?php if (!$baris): ?>
  <div class="alert alert-info pantau-kosong">
    <b>Belum ada siswa yang masuk mengerjakan ujian ini.</b>
    Daftar akan terisi sendiri begitu siswa membuka soal (muat ulang popup ini untuk memperbarui).
  </div>
<?php else: ?>
  <div class="table-wrap">
    <table class="tbl pantau-tbl">
      <thead><tr>
        <th class="center">No</th><th>Nama Siswa</th><th>NISN</th><th>Kelas</th>
        <th>Status</th><th class="center">Pelanggaran</th>
      </tr></thead>
      <tbody>
      <?php foreach ($baris as $i => $b): ?>
        <?php
        $aktif = sesi_sedang_ujian($b);
        $langgar = (int) $b['pelanggaran'];
        ?>
        <tr<?= $aktif ? ' class="pantau-aktif"' : '' ?>>
          <td class="center"><?= $i + 1 ?></td>
          <td><b><?= e((string) $b['nama']) ?></b>
            <?php if ($aktif && trim((string) $b['mulai']) !== ''): ?>
              <br><small class="mut">Mulai <?= e(waktu_id((string) $b['mulai'])) ?></small>
            <?php endif; ?></td>
          <td><small><?= e((string) ($b['nisn'] ?: '-')) ?></small></td>
          <td><small><?= e($b['kelas'] ? kelas_nama_rapi((string) $b['kelas']) : '-') ?></small></td>
          <td>
            <?php if ($aktif): ?>
              <span class="pil pil-ok">Sedang ujian</span>
            <?php else: ?>
              <span class="pil pil-mut">Selesai</span>
            <?php endif; ?>
          </td>
          <td class="center">
            <?php if ($langgar > 0): ?>
              <span class="pil <?= $langgar >= $batas ? 'pil-err' : 'pil-warn' ?>"><?= $langgar ?> kali</span>
            <?php else: ?>
              <span class="mut">0</span>
            <?php endif; ?>
          </td>
        </tr>
      <?php endforeach; ?>
      </tbody>
    </table>
  </div>
  <p class="ket pantau-catatan">
    Pelanggaran dihitung setiap kali siswa berpindah tab / keluar layar penuh.
    Batas <?= $batas ?> kali — jawaban otomatis dikumpulkan saat batas tercapai.
  </p>
<?php endif; ?>
<p class="ket pantau-waktu">Diperbarui <?= e(waktu_id(date('Y-m-d H:i:s'))) ?></p>
