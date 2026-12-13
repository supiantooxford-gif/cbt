<?php
/**
 * JADWAL ASESMEN & TOKEN UJIAN (akun Admin Operator).
 *
 * Permintaan pemilik: "Pada akun operator tambahkan fitur untuk mengaktifkan soal sesuai jadwal
 * asesmen/ujian dan tambahkan generate token (per mata pelajaran yang akan diujikan). Nomer token
 * ini akan diinput oleh siswa sebelum mengerjakan soal."
 *
 * - Jadwal = `ujian.mulai` .. `ujian.selesai`; di luar jendela itu siswa TIDAK dapat masuk.
 * - Token = `ujian.token` (satu ujian = satu mata pelajaran, jadi token memang per mata pelajaran).
 *   Kosong = ujian tanpa token.
 *
 * v1.22.0 (permintaan pemilik): tiap baris ujian punya tombol LEMBAR CETAK ADMINISTRASI —
 * **Daftar Hadir** (`cetak_daftar_hadir.php`) dan **Berita Acara** (`cetak_berita_acara.php`).
 * Nama pengawas diketik pada bilah alat lembar cetak dan tidak disimpan.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';

$u = require_sekolah();
if (!is_operator() && !is_super()) {
    tolak403('Halaman ini untuk Admin Operator sekolah.');
}

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_guard();
    $aksi = teks($_POST['aksi'] ?? '', 24);
    $id = (int) ($_POST['id'] ?? 0);
    $uj = ujian_by_id($id);
    if (!$uj) {
        flash('Ujian tidak ditemukan.', 'err');
        redirect('jadwal_token.php');
    }

    if ($aksi === 'jadwal') {
        $mulai = teks($_POST['mulai'] ?? '', 20);
        $selesai = teks($_POST['selesai'] ?? '', 20);
        $aktifkan = isset($_POST['aktifkan']);
        // v1.33.0: zona waktu (WIB/WITA/WIT) — jam yang DIKETIK dibaca pada zona pilihan operator,
        // lalu digeser ke zona simpan (WIB) sebelum disimpan (lihat inc/config.php).
        $zona = zona_ujian_sah(teks($_POST['zona'] ?? '', 6));
        // Normalisasi "YYYY-MM-DDTHH:MM" (input datetime-local) -> "YYYY-MM-DD HH:MM:00" pada zona
        // pilihan, lalu -> "YYYY-MM-DD HH:MM:00" zona simpan.
        $rapikan = function (string $v) use ($zona): ?string {
            $v = str_replace('T', ' ', trim($v));
            if ($v === '') {
                return null;
            }
            $ts = strtotime($v);
            if ($ts === false) {
                return null;
            }
            return ujian_zona_dari_lokal(date('Y-m-d H:i:s', $ts), $zona);
        };
        $m = $rapikan($mulai);
        $s = $rapikan($selesai);
        // Isian "YYYY-MM-DDTHH:MM" tidak sah -> strtotime bisa menghasilkan nilai aneh; tolak bila
        // yang diketik tidak kosong tetapi tidak terbaca.
        $salahIsi = (trim($mulai) !== '' && $m === null) || (trim($selesai) !== '' && $s === null);
        if ($salahIsi) {
            flash('Tanggal/jam tidak dikenali. Periksa kembali isian Mulai dan Selesai.', 'err');
        } elseif ($m !== null && $s !== null && strtotime($s) <= strtotime($m)) {
            flash('Waktu selesai harus setelah waktu mulai.', 'err');
        } else {
            $n = (int) val('SELECT COUNT(*) FROM soal WHERE ujian_id = ?', [$id], 0);
            $kn = count(ujian_kelas_ids($id));
            if ($aktifkan && ($n === 0 || $kn === 0)) {
                flash('Ujian belum dapat diaktifkan: soal dan kelas sasarannya harus lengkap.', 'err');
            } else {
                $status = $aktifkan ? 'aktif' : (string) $uj['status'];
                q('UPDATE ujian SET mulai = ?, selesai = ?, zona = ?, status = ?, diubah = ? WHERE id = ? AND sekolah_id = ?',
                    [$m, $s, $zona, $status, date('Y-m-d H:i:s'), $id, sekolah_id()]);
                flash(($aktifkan
                    ? 'Jadwal disimpan dan ujian DIAKTIFKAN sesuai jadwal.'
                    : 'Jadwal ujian disimpan.') . ' Zona waktu: ' . zona_ujian_label($zona) . '.', 'ok');
            }
        }
    } elseif ($aksi === 'token') {
        $token = strtoupper(trim(teks($_POST['token'] ?? '', 12)));
        if ($token !== '' && !preg_match('/^[A-Z0-9]{4,12}$/', $token)) {
            flash('Token hanya boleh huruf/angka (4–12 karakter).', 'err');
        } else {
            q('UPDATE ujian SET token = ?, token_dibuat = ? WHERE id = ? AND sekolah_id = ?',
                [$token !== '' ? $token : null, $token !== '' ? date('Y-m-d H:i:s') : null, $id, sekolah_id()]);
            flash($token !== ''
                ? 'Token untuk ' . (string) mapel_nama((int) ($uj['mapel_id'] ?? 0)) . ': ' . $token
                  . ' — berikan kepada siswa sebelum ujian dimulai.'
                : 'Token dihapus: ujian ini dapat dikerjakan tanpa token.', 'ok');
        }
    } elseif ($aksi === 'token_acak') {
        $token = token_buat(TOKEN_PANJANG);
        q('UPDATE ujian SET token = ?, token_dibuat = ? WHERE id = ? AND sekolah_id = ?',
            [$token, date('Y-m-d H:i:s'), $id, sekolah_id()]);
        flash('Token baru untuk ' . (string) mapel_nama((int) ($uj['mapel_id'] ?? 0)) . ': ' . $token, 'ok');
    } elseif ($aksi === 'tutup') {
        q('UPDATE ujian SET status = ?, selesai = COALESCE(selesai, ?), diubah = ? WHERE id = ? AND sekolah_id = ?',
            ['selesai', date('Y-m-d H:i:s'), date('Y-m-d H:i:s'), $id, sekolah_id()]);
        flash('Ujian ditutup.', 'warn');
    }
    redirect('jadwal_token.php');
}

$daftar = all("SELECT uj.*, m.nama AS mapel, g.nama AS guru,
        (SELECT COUNT(*) FROM soal s WHERE s.ujian_id = uj.id) AS jumlah_soal,
        (SELECT COUNT(*) FROM ujian_kelas uk WHERE uk.ujian_id = uj.id) AS kelas,
        (SELECT GROUP_CONCAT(k.nama, ', ') FROM ujian_kelas uk JOIN kelas k ON k.id = uk.kelas_id
            WHERE uk.ujian_id = uj.id) AS kelas_nama,
        (SELECT COUNT(*) FROM sesi_ujian su WHERE su.ujian_id = uj.id) AS sesi
    FROM ujian uj LEFT JOIN mapel m ON m.id = uj.mapel_id LEFT JOIN guru g ON g.id = uj.guru_id
    WHERE uj.sekolah_id = ? ORDER BY uj.id DESC", [sekolah_id()]);
$perMapel = all("SELECT m.id, m.nama, m.kktp, COUNT(uj.id) AS jml
    FROM mapel m LEFT JOIN ujian uj ON uj.mapel_id = m.id AND uj.sekolah_id = ?
    WHERE m.sekolah_id = ? GROUP BY m.id ORDER BY m.urutan, m.nama", [sekolah_id(), sekolah_id()]);

page_top('Jadwal Asesmen & Token');
?>
<div class="alert alert-info">
  <b>Cara kerja.</b> Tentukan <b>jadwal</b> (mulai &amp; selesai) tiap ujian lalu aktifkan —
  siswa hanya dapat masuk pada rentang waktu itu. Bila <b>token</b> diisi, siswa wajib mengetikkan
  token tersebut sebelum soal terbuka, sehingga soal tidak bocor sebelum ujian dimulai.
  Jam diisi pada <b>zona waktu</b> yang dipilih (WIB, WITA, atau WIT) supaya sesuai lokasi sekolah;
  tombol <b>Lihat Ujian</b> menampilkan peserta yang sedang mengerjakan beserta pelanggarannya.
</div>

<div class="card">
  <div class="card-head">
    <h3>Daftar Ujian, Jadwal, dan Token</h3>
    <div class="sub"><?= count($daftar) ?> ujian &middot; token berlaku per mata pelajaran</div>
  </div>
  <div class="table-wrap">
    <table class="tbl">
      <thead><tr>
        <th>No</th><th>Ujian / Mata Pelajaran</th><th>Kelas Sasaran</th>
        <th class="center">Soal</th><th class="center">KKTP</th><th>Jadwal</th>
        <th>Keadaan</th><th class="center">Token</th><th class="center">Peserta</th><th class="kanan">Aksi</th>
      </tr></thead>
      <tbody>
      <?php foreach ($daftar as $i => $r): ?>
        <?php $jd = ujian_jadwal($r); $tk = ujian_token($r); $zona = ujian_zona($r); ?>
        <tr>
          <td><?= $i + 1 ?></td>
          <td><b><?= e((string) $r['judul']) ?></b><br>
            <small class="mut"><?= e((string) ($r['mapel'] ?: '-')) ?>
              <?php if (trim((string) $r['guru']) !== ''): ?> &middot; <?= e((string) $r['guru']) ?><?php endif; ?></small></td>
          <td><small><?= e((string) ($r['kelas_nama'] ?: '-')) ?></small></td>
          <td class="center"><?= (int) $r['jumlah_soal'] ?></td>
          <td class="center"><?= r1(kktp_berlaku($r)) ?></td>
          <td><small>
            <?php // v1.33.0: jam ditampilkan pada ZONA UJIAN (WIB/WITA/WIT) yang dipilih operator. ?>
            <?php if (trim((string) $r['mulai']) === '' && trim((string) $r['selesai']) === ''): ?>
              <span class="mut">tanpa jadwal</span>
            <?php else: ?>
              Mulai: <?= e($r['mulai'] ? waktu_zona_id((string) $r['mulai'], $zona) : '-') ?><br>
              Selesai: <?= e($r['selesai'] ? waktu_zona_id((string) $r['selesai'], $zona) : '-') ?>
            <?php endif; ?>
          </small></td>
          <td>
            <?php if ($jd['keadaan'] === 'buka' || $jd['keadaan'] === 'selalu'): ?>
              <span class="pil pil-ok">Terbuka</span>
            <?php elseif ($jd['keadaan'] === 'belum'): ?>
              <span class="pil pil-warn">Belum dibuka</span>
            <?php elseif ((string) $r['status'] === 'selesai'): ?>
              <span class="pil pil-mut">Ditutup</span>
            <?php else: ?>
              <span class="pil pil-err">Draf</span>
            <?php endif; ?>
            <br><small class="mut"><?= e($jd['pesan']) ?></small>
          </td>
          <td class="center">
            <?php if ($tk === ''): ?>
              <span class="pil pil-mut">tanpa token</span>
            <?php else: ?>
              <span class="kotak-kode" id="token<?= (int) $r['id'] ?>" style="font-size:.9rem"><?= e($tk) ?></span><br>
              <small class="mut"><?= e($r['token_dibuat'] ? waktu_id((string) $r['token_dibuat']) : '') ?></small>
            <?php endif; ?>
          </td>
          <td class="center"><?= (int) $r['sesi'] ?></td>
          <td class="kanan">
            <?php // Aksi per baris disusun DUA KOLOM supaya tetap ringkas di kolom "Aksi" yang sempit:
                  //   kiri  = lembar cetak administrasi (Daftar Hadir, Berita Acara) — v1.22.0
                  //   kanan = Atur (popup, v1.32.0) dan Lihat Ujian (pantau peserta, v1.33.0)
                  // Tombol "Lihat Ujian" berada TEPAT DI BAWAH "Atur" (permintaan pemilik).
                  // Dialognya sendiri DICETAK DI LUAR tabel (lihat bawah) supaya tidak mengganggu
                  // tata letak baris & tidak terpotong oleh kartu (`.card{overflow:hidden}`). ?>
            <div class="aksi-ujian">
              <?php // Kelas `aksi-cetak` DIPERTAHANKAN pada kelompok tautan cetak: uji tampilan
                    // v1.22.0 memakainya untuk memastikan kedua tombol terlihat & cukup besar. ?>
              <div class="aksi-kolom aksi-cetak">
                <a class="btn btn-sm" href="cetak_daftar_hadir.php?id=<?= (int) $r['id'] ?>" target="_blank"
                   title="Cetak daftar hadir peserta ujian">Daftar Hadir</a>
                <a class="btn btn-sm" href="cetak_berita_acara.php?id=<?= (int) $r['id'] ?>" target="_blank"
                   title="Cetak berita acara pelaksanaan ujian">Berita Acara</a>
              </div>
              <div class="aksi-kolom">
                <button type="button" class="btn btn-sm btn-atur" data-atur="atur<?= (int) $r['id'] ?>"
                        aria-haspopup="dialog" title="Atur jadwal dan token ujian ini">Atur</button>
                <button type="button" class="btn btn-sm btn-pantau" data-pantau="<?= (int) $r['id'] ?>"
                        data-judul="<?= e((string) $r['judul']) ?>" aria-haspopup="dialog"
                        title="Lihat peserta yang sedang mengerjakan ujian ini">Lihat Ujian</button>
              </div>
            </div>
          </td>
        </tr>
      <?php endforeach; ?>
      <?php if (!$daftar): ?>
        <tr><td colspan="10" class="kosong"><b>Belum ada ujian.</b>
          Ujian dibuat oleh akun Guru pada menu Ujian &amp; Soal; setelah itu jadwal &amp; tokennya diatur di sini.</td></tr>
      <?php endif; ?>
      </tbody>
    </table>
  </div>
</div>

<?php // ============================================================================================
      // POPUP "Atur" (v1.32.0) dicetak DI LUAR tabel: di dalam sel tabel dialog ikut terkena
      // `overflow:hidden` kartu dan mengganggu tinggi baris. Tombolnya tetap menunjuk lewat id.
      // v1.33.0: di dalam popup ditambahkan pilihan ZONA WAKTU (WIB/WITA/WIT).
      ?>
<?php foreach ($daftar as $r): ?>
  <?php
  $zona = ujian_zona($r);
  $tk = ujian_token($r);
  $adaJadwal = trim((string) $r['mulai']) !== '' || trim((string) $r['selesai']) !== '';
  $mulaiLokal = ujian_zona_ke_lokal((string) ($r['mulai'] ?? ''), $zona);
  $selesaiLokal = ujian_zona_ke_lokal((string) ($r['selesai'] ?? ''), $zona);
  ?>
  <dialog class="dlg-atur" id="atur<?= (int) $r['id'] ?>">
    <div class="dlg-kepala">
      <div class="dlg-judul">
        <h3>Atur Ujian</h3>
        <p class="dlg-sub"><b><?= e((string) $r['judul']) ?></b><br>
          <?= e((string) ($r['mapel'] ?: '-')) ?>
          &middot; Kelas <?= e((string) ($r['kelas_nama'] ?: '-')) ?>
          &middot; <?= (int) $r['jumlah_soal'] ?> soal
          &middot; KKTP <?= r1(kktp_berlaku($r)) ?>
          &middot; <?= (int) $r['sesi'] ?> peserta</p>
      </div>
      <button type="button" class="dlg-tutup" data-tutup aria-label="Tutup">&times;</button>
    </div>
    <div class="dlg-isi">
      <section class="dlg-bagian">
        <h4>Jadwal Ujian</h4>
        <form method="post">
          <?= csrf_field() ?>
          <input type="hidden" name="aksi" value="jadwal">
          <input type="hidden" name="id" value="<?= (int) $r['id'] ?>">
          <div class="field">
            <label for="zona<?= (int) $r['id'] ?>">Zona waktu</label>
            <select name="zona" id="zona<?= (int) $r['id'] ?>" data-zona
                    data-zona-lama="<?= e($zona) ?>" data-ada-jadwal="<?= $adaJadwal ? '1' : '0' ?>">
              <?php foreach (zona_ujian_list() as $kode => $offset): ?>
                <option value="<?= e($kode) ?>"<?= $kode === $zona ? ' selected' : '' ?>><?= e(zona_ujian_label($kode)) ?></option>
              <?php endforeach; ?>
            </select>
            <div class="ket">Pilih sesuai lokasi Anda — zona komputer ini terdeteksi otomatis.
              Jam Mulai &amp; Selesai di bawah memakai zona yang dipilih; bila zonanya diubah,
              jamnya ikut digeser supaya waktu pelaksanaan tidak berubah.</div>
          </div>
          <div class="form-grid f2">
            <div class="field"><label>Mulai</label>
              <input type="datetime-local" name="mulai"
                     value="<?= e($mulaiLokal ? date('Y-m-d\TH:i', (int) strtotime($mulaiLokal)) : '') ?>"></div>
            <div class="field"><label>Selesai</label>
              <input type="datetime-local" name="selesai"
                     value="<?= e($selesaiLokal ? date('Y-m-d\TH:i', (int) strtotime($selesaiLokal)) : '') ?>"></div>
          </div>
          <label class="cek"><input type="checkbox" name="aktifkan" value="1"
            <?= (string) $r['status'] === 'aktif' ? 'checked' : '' ?>> Aktifkan ujian sesuai jadwal</label>
          <div class="ket">Di luar rentang waktu ini siswa tidak dapat masuk mengerjakan soal.</div>
          <div class="dlg-kaki">
            <button class="btn btn-sm btn-utama" type="submit">Simpan Jadwal</button>
            <span class="ket dlg-zona-kini">Tersimpan: <?= e(zona_ujian_label($zona)) ?></span>
          </div>
        </form>
      </section>
      <section class="dlg-bagian">
        <h4>Token Ujian</h4>
        <form method="post">
          <?= csrf_field() ?>
          <input type="hidden" name="aksi" value="token">
          <input type="hidden" name="id" value="<?= (int) $r['id'] ?>">
          <div class="field"><label>Token (kosongkan bila tidak perlu)</label>
            <input type="text" name="token" value="<?= e($tk) ?>" maxlength="12" placeholder="mis. K7M2QP">
          </div>
          <div class="ket">Token hanya huruf/angka, 4–12 karakter. Kosongkan lalu simpan
            bila ujian tidak perlu token.</div>
          <div class="dlg-kaki">
            <button class="btn btn-sm btn-utama" type="submit">Simpan Token</button>
          </div>
        </form>
        <div class="dlg-kaki">
          <form method="post" data-confirm="Buat token acak baru untuk ujian ini?">
            <?= csrf_field() ?>
            <input type="hidden" name="aksi" value="token_acak"><input type="hidden" name="id" value="<?= (int) $r['id'] ?>">
            <button class="btn btn-sm" type="submit">Generate Token Acak</button>
          </form>
          <?php if ($tk !== ''): ?>
            <button class="btn btn-sm" type="button" data-salin="<?= e('#token' . (int) $r['id']) ?>">Salin Token</button>
          <?php endif; ?>
        </div>
      </section>
      <section class="dlg-bagian">
        <h4>Aksi Lain</h4>
        <div class="dlg-kaki">
          <a class="btn btn-sm" href="ujian_edit.php?id=<?= (int) $r['id'] ?>#daftarSoal">Lihat Soal</a>
          <div class="kanan-sisi">
            <form method="post" data-confirm="Tutup ujian ini sekarang?">
              <?= csrf_field() ?>
              <input type="hidden" name="aksi" value="tutup"><input type="hidden" name="id" value="<?= (int) $r['id'] ?>">
              <button class="btn btn-sm btn-bahaya" type="submit">Tutup Ujian</button>
            </form>
            <button class="btn btn-sm" type="button" data-tutup>Selesai</button>
          </div>
        </div>
      </section>
    </div>
  </dialog>
<?php endforeach; ?>

<?php // ============================================================================================
      // POPUP "LIHAT UJIAN" (v1.33.0) — permintaan pemilik: tombol di bawah "Atur" yang menampilkan
      // peserta ujian: No, Nama Siswa, NISN, Kelas, Status (sedang ujian/selesai), dan Pelanggaran
      // (berapa kali membuka tab lain). Isinya dimuat dari `pantau_ujian.php` dan diperbarui
      // otomatis setiap 15 detik selama popup terbuka (lihat initPantau() di assets/app.js).
      ?>
<dialog class="dlg-atur dlg-pantau" id="dlgPantau" aria-labelledby="pantauJudul">
  <div class="dlg-kepala">
    <div class="dlg-judul">
      <h3 id="pantauJudul">Lihat Ujian</h3>
      <p class="dlg-sub" id="pantauSub">Peserta yang sedang mengerjakan dan yang sudah selesai.</p>
    </div>
    <button type="button" class="dlg-tutup" data-tutup aria-label="Tutup">&times;</button>
  </div>
  <div class="dlg-isi">
    <div id="pantauIsi" class="pantau-isi" aria-live="polite">
      <p class="pantau-memuat">Memuat data peserta…</p>
    </div>
    <div class="dlg-kaki">
      <span class="ket" id="pantauKet">Diperbarui otomatis setiap 15 detik.</span>
      <div class="kanan-sisi">
        <button class="btn btn-sm" type="button" data-pantau-muat>Muat ulang</button>
        <button class="btn btn-sm" type="button" data-tutup>Selesai</button>
      </div>
    </div>
  </div>
</dialog>

<div class="grid g21">
  <div class="card">
    <div class="card-head"><h3>KKTP per Mata Pelajaran</h3>
      <div class="sub">Batas ketuntasan yang dipakai ujian pada mapel tersebut</div></div>
    <div class="table-wrap">
      <table class="tbl">
        <thead><tr><th>No</th><th>Mata Pelajaran</th><th class="center">KKTP</th>
          <th class="center">Ujian</th><th class="center">Sumber</th></tr></thead>
        <tbody>
        <?php foreach ($perMapel as $i => $m): ?>
          <tr>
            <td><?= $i + 1 ?></td>
            <td><?= e($m['nama']) ?></td>
            <td class="center"><b><?= r1($m['kktp'] !== null && $m['kktp'] !== '' ? (float) $m['kktp'] : (float) setting('kkm', '75')) ?></b></td>
            <td class="center"><?= (int) $m['jml'] ?></td>
            <td class="center"><small class="mut">
              <?= ($m['kktp'] !== null && $m['kktp'] !== '') ? 'diatur per mapel' : 'memakai KKM sekolah' ?></small></td>
          </tr>
        <?php endforeach; ?>
        </tbody>
      </table>
    </div>
  </div>
  <div class="card">
    <div class="card-head"><h3>Petunjuk Singkat</h3></div>
    <div class="card-body">
      <ul class="poin-list">
        <li><b>Jadwal</b> menentukan kapan siswa boleh membuka soal. Sebelum waktu mulai, siswa
          melihat keterangan "belum dibuka"; setelah waktu selesai, ujian tertutup sendiri.</li>
        <li><b>Token</b> diminta kepada siswa <i>sebelum</i> soal terbuka; berikan token saat
          pengawas mulai membuka ujian. Token per mata pelajaran (satu ujian = satu mapel).</li>
        <li>Token boleh diganti kapan saja; siswa yang belum masuk harus memakai token terbaru.</li>
        <li>Uji coba token dilakukan maksimal <?= (int) TOKEN_MAKS_COBA ?> kali per sesi siswa.</li>
        <li>Ujian tanpa jadwal dan tanpa token tetap dapat dikerjakan selama statusnya aktif.</li>
        <li><b>Zona waktu</b> pada popup <b>Atur</b> menentukan jam mana yang dipakai saat mengisi
          jadwal: <b>WIB (UTC+7)</b>, <b>WITA (UTC+8)</b>, atau <b>WIT (UTC+9)</b>. Pilih sesuai lokasi
          sekolah — zona komputer terdeteksi otomatis. Jam tetap disimpan pada satu acuan (WIB)
          sehingga penguncian jadwal tidak berubah; yang bergeser hanya tampilannya.</li>
        <li><b>Lihat Ujian</b> (di bawah tombol Atur) menampilkan peserta ujian: nomor, nama siswa,
          NISN, kelas, status (<b>sedang ujian</b> / <b>selesai</b>), dan jumlah <b>pelanggaran</b>
          (berapa kali siswa membuka tab/jendela lain). Daftarnya diperbarui otomatis selama popup
          terbuka.</li>
        <li><b>Daftar Hadir &amp; Berita Acara</b> — dua tautan pertama pada kolom <b>Aksi</b> mencetak
          lembar administrasi ujian (A4 potrait). <b>Daftar hadir</b> memuat seluruh siswa kelas sasaran
          beserta kolom tanda tangan, lalu ditandatangani <b>Operator</b> dan <b>Pengawas</b>;
          <b>berita acara</b> ditandatangani <b>Pengawas</b>, <b>Operator</b>, dan <b>Kepala
          Sekolah/Madrasah</b>. Nama pengawas diketik pada lembar cetak dan tidak disimpan, sedangkan
          nama operator serta kepala sekolah/madrasah terisi otomatis.</li>
      </ul>
    </div>
  </div>
</div>
<?php page_bottom();
