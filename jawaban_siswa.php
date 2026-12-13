<?php
/**
 * LIHAT JAWABAN SISWA — jawaban satu peserta ujian per butir soal.
 *
 * Permintaan pemilik (v1.35.0): *"Tambahkan fitur lihat jawaban siswa. Tujuannya untuk mengetahui
 * jawaban per siswanya."* Dibuka lewat tombol **Lihat Jawaban** pada kolom **Aksi** tabel
 * *Daftar Nilai Siswa* (`hasil_ujian.php`) dan dari halaman Koreksi.
 *
 * Isi halaman: identitas peserta + ringkasan nilai, lalu SATU kartu per butir soal berisi
 * pertanyaan, **jawaban siswa**, **kunci jawaban**, status penilaian, dan skor butir.
 * Tampilan jawaban disusun modul bersama `inc/jawaban.php` (satu sumber aturan) sehingga angkanya
 * selalu sama dengan Daftar Nilai.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';
require_once __DIR__ . '/inc/jawaban.php';

$u = require_sekolah();
if (!is_guru() && !is_operator() && !is_super()) {
    tolak403('Halaman ini untuk akun Guru atau pengelola sekolah.');
}

$sesiId = (int) ($_GET['sesi'] ?? 0);
// Anti-IDOR: sesi dibatasi sekolah yang sedang aktif.
$sesi = one('SELECT * FROM sesi_ujian WHERE id = ? AND sekolah_id = ?', [$sesiId, sekolah_id()]);
if (!$sesi) {
    flash('Sesi ujian tidak ditemukan.', 'err');
    redirect('hasil.php');
}
$uj = ujian_by_id((int) $sesi['ujian_id']);
if (!$uj) {
    redirect('hasil.php');
}
if (is_guru() && (int) $uj['guru_id'] !== (int) (guru_saya()['id'] ?? 0)) {
    tolak403('Ujian ini bukan milik Anda.');
}
$siswa = one('SELECT * FROM siswa WHERE id = ? AND sekolah_id = ?', [(int) $sesi['siswa_id'], sekolah_id()]);

$soal = soal_ujian((int) $uj['id']);
$jwb = jawaban_sesi($sesiId);
$kkm = kktp_berlaku($uj);
$uraian = skor_uraian_peta((int) $uj['id'], [$sesiId])[$sesiId]
    ?? ['skor' => 0.0, 'maks' => 0.0, 'butir' => 0, 'dikoreksi' => 0, 'ada' => false];

$saring = teks($_GET['saring'] ?? '', 12);
$daftar = [];
$jumlah = ['semua' => 0, 'salah' => 0, 'kosong' => 0, 'benar' => 0];
foreach ($soal as $i => $s) {
    $b = jawaban_siswa_butir($s, $jwb[(int) $s['id']] ?? null, $uj, $sesiId);
    $b['no'] = $i + 1;
    $b['soal'] = $s;
    $jumlah['semua']++;
    if ($b['status'] === 'kosong') {
        $jumlah['kosong']++;
    } elseif ($b['status'] === 'benar') {
        $jumlah['benar']++;
    } elseif ($b['status'] === 'salah') {
        $jumlah['salah']++;
    }
    if ($saring === 'salah' && !in_array($b['status'], ['salah', 'sebagian'], true)) {
        continue;
    }
    if ($saring === 'kosong' && $b['status'] !== 'kosong') {
        continue;
    }
    $daftar[] = $b;
}

$namaKelas = (string) val('SELECT k.nama FROM kelas k JOIN siswa s ON s.kelas_id = k.id WHERE s.id = ?', [(int) $sesi['siswa_id']], '');
$skorTotal = 0.0;
foreach ($daftar as $b) {
    $skorTotal += (float) $b['skor'];
}

page_top('Jawaban Siswa');
?>
<div class="card">
  <div class="card-head">
    <h3>Jawaban: <?= e((string) ($siswa['nama'] ?? '-')) ?></h3>
    <div class="sub"><?= e((string) $uj['judul']) ?> &middot;
      <?= e((string) mapel_nama((int) ($uj['mapel_id'] ?? 0))) ?> &middot;
      <?= e((string) $uj['jenis_ujian']) ?></div>
    <div class="kanan row-actions">
      <a class="btn btn-sm" href="koreksi.php?sesi=<?= (int) $sesiId ?>">Koreksi Uraian</a>
      <a class="btn btn-sm" href="hasil_ujian.php?id=<?= (int) $uj['id'] ?>">Kembali ke Daftar Nilai</a>
    </div>
  </div>
  <div class="card-body">
    <div class="grid g4">
      <div class="jawab-identitas">
        <small class="mut">Nama Siswa</small>
        <b><?= e((string) ($siswa['nama'] ?? '-')) ?></b>
      </div>
      <div class="jawab-identitas">
        <small class="mut">NIS / NISN</small>
        <b><?= e((string) ($siswa['nis'] ?? '-')) ?> / <?= e((string) ($siswa['nisn'] ?: '-')) ?></b>
      </div>
      <div class="jawab-identitas">
        <small class="mut">Kelas</small>
        <b><?= e($namaKelas !== '' ? kelas_nama_rapi($namaKelas) : '-') ?></b>
      </div>
      <div class="jawab-identitas">
        <small class="mut">Nilai Ujian (KKTP <?= r1($kkm) ?>)</small>
        <b><?= r1($sesi['nilai']) ?></b>
        <?php if ((float) $sesi['nilai'] >= $kkm): ?>
          <span class="pil pil-ok">Tuntas</span>
        <?php else: ?><span class="pil pil-err">Belum</span><?php endif; ?>
      </div>
    </div>

    <div class="jawab-ringkas">
      <span class="pil pil-ok">Benar: <?= (int) $sesi['benar'] ?></span>
      <span class="pil pil-err">Salah: <?= (int) $sesi['salah'] ?></span>
      <span class="pil pil-mut">Kosong: <?= (int) $sesi['kosong'] ?></span>
      <?php if ((int) $uraian['butir'] > 0): ?>
        <span class="pil <?= (int) $uraian['dikoreksi'] > 0 ? 'pil-info' : 'pil-warn' ?>">
          Skor Uraian: <?= r1($uraian['skor']) ?> / <?= r1($uraian['maks']) ?>
          <?= (int) $uraian['dikoreksi'] > 0 ? '(dikoreksi guru)' : '(otomatis)' ?></span>
      <?php endif; ?>
      <span class="pil pil-info">Skor butir tampil: <?= r1($skorTotal) ?></span>
      <span class="pil pil-mut">Pelanggaran: <?= (int) $sesi['pelanggaran'] ?></span>
      <?php if (trim((string) $sesi['mulai']) !== ''): ?>
        <span class="pil pil-mut">Mulai: <?= e(waktu_id((string) $sesi['mulai'])) ?></span>
      <?php endif; ?>
      <?php if (trim((string) $sesi['selesai']) !== ''): ?>
        <span class="pil pil-mut">Selesai: <?= e(waktu_id((string) $sesi['selesai'])) ?></span>
      <?php endif; ?>
    </div>

    <div class="jawab-saring">
      <b>Saring jawaban:</b>
      <a class="btn btn-sm<?= $saring === '' ? ' btn-utama' : '' ?>"
         href="jawaban_siswa.php?sesi=<?= (int) $sesiId ?>">Semua (<?= (int) $jumlah['semua'] ?>)</a>
      <a class="btn btn-sm<?= $saring === 'salah' ? ' btn-utama' : '' ?>"
         href="jawaban_siswa.php?sesi=<?= (int) $sesiId ?>&amp;saring=salah">Salah (<?= (int) $jumlah['salah'] ?>)</a>
      <a class="btn btn-sm<?= $saring === 'kosong' ? ' btn-utama' : '' ?>"
         href="jawaban_siswa.php?sesi=<?= (int) $sesiId ?>&amp;saring=kosong">Kosong (<?= (int) $jumlah['kosong'] ?>)</a>
    </div>
  </div>
</div>

<?php if (!$soal): ?>
  <div class="card"><div class="card-body"><div class="kosong">
    Ujian ini belum memiliki soal.</div></div></div>
<?php elseif (!$daftar): ?>
  <div class="card"><div class="card-body"><div class="kosong">
    Tidak ada butir yang cocok dengan saringan ini.</div></div></div>
<?php endif; ?>

<?php foreach ($daftar as $b): ?>
  <?php $s = $b['soal']; ?>
  <div class="card jawab-kartu">
    <div class="card-head">
      <h3>Soal <?= (int) $b['no'] ?></h3>
      <div class="sub"><?= e(jenis_soal_label((string) $s['jenis'])) ?>
        &middot; skor maks <?= r1($b['maks']) ?></div>
      <div class="kanan row-actions">
        <span class="pil <?= e($b['pil']) ?>"><?= e($b['label']) ?></span>
        <span class="field-chip">Skor <?= r1($b['skor']) ?> / <?= r1($b['maks']) ?></span>
      </div>
    </div>
    <div class="card-body">
      <div class="soal-teks"><?= nl2br(e((string) $s['pertanyaan'])) ?></div>
      <?php if (soal_gambar($s) !== ''): ?>
        <div class="soal-gambar">
          <img src="<?= e(soal_gambar($s)) ?>" alt="Gambar soal nomor <?= (int) $b['no'] ?>">
        </div>
      <?php endif; ?>

      <div class="jawab-dua">
        <div class="jawab-kotak jawab-siswa">
          <b>Jawaban Siswa</b>
          <?php if ($b['status'] === 'kosong'): ?>
            <p class="mut">(tidak dijawab)</p>
          <?php else: ?>
            <?php foreach ($b['jawab'] as $baris): ?>
              <p><?= nl2br(e($baris)) ?></p>
            <?php endforeach; ?>
          <?php endif; ?>
        </div>
        <div class="jawab-kotak jawab-kunci">
          <b>Kunci Jawaban</b>
          <?php if (!$b['kunci']): ?>
            <p class="mut">-</p>
          <?php else: ?>
            <?php foreach ($b['kunci'] as $baris): ?>
              <p><?= nl2br(e($baris)) ?></p>
            <?php endforeach; ?>
          <?php endif; ?>
        </div>
      </div>

      <p class="ket">
        <?php if ($b['manual']): ?>
          Skor butir ini ditetapkan sendiri oleh guru (hasil koreksi).
        <?php elseif ((string) $s['jenis'] === 'uraian'): ?>
          Skor butir uraian ini masih hasil penilaian otomatis dari kata kunci —
          <a href="koreksi.php?sesi=<?= (int) $sesiId ?>">koreksi sekarang</a>.
        <?php else: ?>
          Dinilai otomatis oleh sistem.
        <?php endif; ?>
      </p>
    </div>
  </div>
<?php endforeach; ?>
<?php page_bottom();
