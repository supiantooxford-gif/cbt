/* =====================================================================================
   Uji tampilan v1.33.0 (Playwright):
   A. ZONA WAKTU (WIB/WITA/WIT) pada popup "Atur"
      - tiga pilihan zona dengan label UTC
      - zona komputer terdeteksi otomatis untuk ujian yang jadwalnya BELUM diisi
      - mengganti zona MENGGESER jam (waktu pelaksanaan tidak berubah)
      - jadwal tersimpan pada zona pilihan & tampil kembali pada zona itu (label zona)
   B. TOMBOL "Lihat Ujian" TEPAT DI BAWAH "Atur" dan popup pemantau pesertanya
      - kolom No/Nama/NISN/Kelas/Status/Pelanggaran
      - pelanggaran tampil apa adanya
      - "Muat ulang" dan pembaruan OTOMATIS setiap 15 detik
      - tidak ada luapan mendatar (1200 & 390), tanpa galat konsol
   Jalankan lewat: bash check_cbt_zona_pantau_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8780';
const UJ = process.env.CBT_UJIAN || '1';
let lulus = 0, gagal = 0;
const ok = (t) => { lulus++; console.log('  ok   ' + t); };
const no = (t) => { gagal++; console.log('  GAGAL ' + t); };
const benar = (t, k) => { k ? ok(t) : no(t); };

async function masuk(page, user, sandi) {
  await page.goto(BASE + '/login.php');
  await page.fill('#username', user);
  await page.fill('#password', sandi);
  await Promise.all([page.waitForNavigation(), page.click('button[type=submit]')]);
}
/** Menjalankan satu perintah SQL pada SALINAN basis data uji (bukan data live). */
function ubahDb(sql, params) {
  const kode = `$p = new PDO("sqlite:" . getenv("DBUJI"));`
    + `$s = $p->prepare(getenv("SQLUJI"));`
    + `$s->execute(json_decode(getenv("PARAMUJI"), true));`;
  require('child_process').execFileSync('php',
    ['-d', 'extension=pdo', '-d', 'extension=pdo_sqlite', '-r', kode],
    { env: { ...process.env, DBUJI: process.env.CBT_DB, SQLUJI: sql, PARAMUJI: JSON.stringify(params) } });
}

const luapan = (page) => page.evaluate(() =>
  Math.max(0, document.documentElement.scrollWidth - document.documentElement.clientWidth));

(async () => {
  const browser = await chromium.launch();
  // Zona "komputer" disetel WITA (UTC+8) supaya deteksi otomatis dapat diperiksa.
  const ctx = await browser.newContext({ timezoneId: 'Asia/Makassar', viewport: { width: 1200, height: 900 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') { galat.push(m.text()); } });
  page.on('pageerror', (e) => galat.push(String(e)));
  let konfirmasiTakTerduga = 0;
  let jawab = null;
  page.on('dialog', async (d) => {
    if (jawab === null) { konfirmasiTakTerduga++; await d.dismiss(); return; }
    const j = jawab; jawab = null; j ? await d.accept() : await d.dismiss();
  });

  console.log('== 0. Kolom Aksi: "Atur" & "Lihat Ujian" di dalam kartu ==');
  await masuk(page, 'operator1', 'sandi12345');
  await page.goto(BASE + '/jadwal_token.php');
  const posisi = await page.evaluate(() => {
    const atur = document.querySelector('button[data-atur]').getBoundingClientRect();
    const lihat = document.querySelector('button[data-pantau]').getBoundingClientRect();
    const card = document.querySelector('.card').getBoundingClientRect();
    return {
      aturBawah: atur.bottom, lihatAtas: lihat.top,
      sebarisVertikal: lihat.top >= atur.bottom - 1,
      lihatDalamKartu: lihat.bottom <= card.bottom + 1 && lihat.top >= card.top - 1,
      sejajarKiri: Math.abs(lihat.left - atur.left) <= 1,
    };
  });
  benar('tombol "Lihat Ujian" berada DI BAWAH tombol "Atur"', posisi.sebarisVertikal === true);
  benar('kedua tombol sejajar pada kolom yang sama', posisi.sejajarKiri === true);
  benar('tombol "Lihat Ujian" tidak terpotong kartu', posisi.lihatDalamKartu === true);
  benar('tanpa luapan mendatar (1200px)', (await luapan(page)) <= 1);

  console.log('== 1. Zona waktu pada popup Atur ==');
  await page.click('button[data-atur]');
  await page.waitForSelector('dialog.dlg-atur[open]');
  const z = await page.evaluate(() => {
    const d = document.querySelector('dialog.dlg-atur[open]');
    const sel = d.querySelector('select[data-zona]');
    return {
      opsi: Array.from(sel.options).map((o) => o.textContent.trim()),
      nilai: sel.value,
      adaJadwal: sel.getAttribute('data-ada-jadwal'),
      ket: (d.querySelector('.dlg-zona-kini') || {}).textContent || '',
    };
  });
  benar('tersedia 3 pilihan zona (' + z.opsi.length + ')', z.opsi.length === 3);
  benar('label zona memuat UTC (WIB/WITA/WIT)',
    z.opsi[0].indexOf('WIB (UTC+7)') === 0 && z.opsi[1].indexOf('WITA (UTC+8)') === 0 &&
    z.opsi[2].indexOf('WIT (UTC+9)') === 0);
  benar('zona komputer ini ditandai pada pilihan', /komputer ini/.test(z.opsi[1]));
  benar('ujian tanpa jadwal: zona komputer (WITA) dipilih otomatis',
    z.adaJadwal === '0' && z.nilai === 'WITA');

  // Isi jam lalu ganti zona: jam ikut digeser, waktu pelaksanaannya tidak berubah.
  await page.fill('dialog.dlg-atur[open] input[name=mulai]', '2027-01-10T07:00');
  await page.fill('dialog.dlg-atur[open] input[name=selesai]', '2027-01-10T09:30');
  await page.selectOption('dialog.dlg-atur[open] select[data-zona]', 'WIT');
  const geser1 = await page.evaluate(() => {
    const d = document.querySelector('dialog.dlg-atur[open]');
    return [d.querySelector('input[name=mulai]').value, d.querySelector('input[name=selesai]').value];
  });
  benar('ganti WITA -> WIT menggeser jam +1 (' + geser1[0] + ')', geser1[0] === '2027-01-10T08:00');
  benar('jam selesai ikut bergeser (' + geser1[1] + ')', geser1[1] === '2027-01-10T10:30');
  await page.selectOption('dialog.dlg-atur[open] select[data-zona]', 'WIB');
  const geser2 = await page.evaluate(() =>
    document.querySelector('dialog.dlg-atur[open] input[name=mulai]').value);
  benar('ganti WIT -> WIB menggeser jam -2 (' + geser2 + ')', geser2 === '2027-01-10T06:00');

  // Simpan pada zona WITA: 07:00 WITA (jam diketik ulang pada WITA).
  await page.selectOption('dialog.dlg-atur[open] select[data-zona]', 'WITA');
  await page.fill('dialog.dlg-atur[open] input[name=mulai]', '2027-01-10T07:00');
  await page.fill('dialog.dlg-atur[open] input[name=selesai]', '2027-01-10T09:30');
  await Promise.all([
    page.waitForNavigation(),
    page.click('dialog.dlg-atur[open] button:has-text("Simpan Jadwal")'),
  ]);
  const pesan = await page.textContent('.alert-ok');
  benar('pesan simpan menyebut zona WITA', /WITA \(UTC\+8\)/.test(pesan));
  const tabel = (await page.textContent('.tbl')).replace(/\s+/g, ' ');
  benar('kolom Jadwal menampilkan "07:00 WITA"', /10 Januari 2027, 07:00 WITA/.test(tabel));
  benar('jam selesai tampil "09:30 WITA"', /10 Januari 2027, 09:30 WITA/.test(tabel));
  benar('tidak ada konfirmasi tak terduga saat menyimpan jadwal', konfirmasiTakTerduga === 0);

  // Buka lagi: jam yang tampil = jam lokal (07:00), bukan jam tersimpan (06:00).
  await page.click('button[data-atur]');
  await page.waitForSelector('dialog.dlg-atur[open]');
  const ulang = await page.evaluate(() => {
    const d = document.querySelector('dialog.dlg-atur[open]');
    return {
      zona: d.querySelector('select[data-zona]').value,
      mulai: d.querySelector('input[name=mulai]').value,
    };
  });
  benar('zona tersimpan WITA dibuka kembali', ulang.zona === 'WITA');
  benar('popup menampilkan jam lokal 07:00', ulang.mulai === '2027-01-10T07:00');
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);

  console.log('== 2. Popup "Lihat Ujian" (pantau peserta) ==');
  await page.click('button[data-pantau]');
  await page.waitForSelector('#dlgPantau[open]');
  await page.waitForFunction(() => {
    const isi = document.getElementById('pantauIsi');
    return isi && isi.querySelector('tbody tr');
  }, null, { timeout: 8000 });
  const isi = await page.evaluate(() => {
    const d = document.getElementById('pantauIsi');
    const baris = Array.from(d.querySelectorAll('tbody tr')).map((tr) =>
      Array.from(tr.querySelectorAll('td')).map((td) => td.textContent.replace(/\s+/g, ' ').trim()));
    return {
      kolom: Array.from(d.querySelectorAll('th')).map((th) => th.textContent.trim()),
      baris,
      ringkas: (d.querySelector('.pantau-ringkas') || {}).textContent || '',
      ket: (document.getElementById('pantauKet') || {}).textContent || '',
    };
  });
  benar('kolom tabel sesuai permintaan (' + isi.kolom.join(', ') + ')',
    isi.kolom.join('|') === 'No|Nama Siswa|NISN|Kelas|Status|Pelanggaran');
  benar('peserta sedang ujian ditampilkan (' + isi.baris.length + ' baris)', isi.baris.length >= 3);
  const adaSedang = isi.baris.some((b) => b[4] === 'Sedang ujian');
  const adaSelesai = isi.baris.some((b) => b[4] === 'Selesai');
  benar('status "Sedang ujian" ada', adaSedang);
  benar('status "Selesai" ada', adaSelesai);
  benar('baris pertama = peserta yang masih mengerjakan', isi.baris[0][4] === 'Sedang ujian');
  benar('nama siswa, NISN, dan kelas terisi',
    isi.baris.every((b) => b[1].length > 2 && b[2].length > 2 && b[3].length > 0));
  benar('pelanggaran tampil apa adanya (ada "3 kali")',
    isi.baris.some((b) => /^3 kali$/.test(b[5])));
  benar('ringkasan jumlah sedang ujian/selesai/peserta ada',
    /Sedang ujian: \d+/.test(isi.ringkas) && /Selesai: \d+/.test(isi.ringkas) && /Peserta: \d+/.test(isi.ringkas));
  benar('keterangan pembaruan otomatis ditulis', /15 detik/.test(isi.ket));
  benar('tanpa luapan mendatar saat popup terbuka', (await luapan(page)) <= 1);

  console.log('== 3. "Muat ulang" mengambil data terbaru ==');
  // Ubah pelanggaran langsung di basis data salinan lalu tekan Muat ulang.
  ubahDb(`UPDATE sesi_ujian SET pelanggaran=3 WHERE ujian_id=? AND pelanggaran=2`, [UJ]);
  await page.click('#dlgPantau [data-pantau-muat]');
  await page.waitForFunction(() => {
    const t = document.getElementById('pantauIsi').textContent;
    return (t.match(/3 kali/g) || []).length >= 2;
  }, null, { timeout: 8000 }).then(() => ok('Muat ulang menampilkan pelanggaran terbaru (3 kali)'))
    .catch(() => no('Muat ulang menampilkan pelanggaran terbaru (3 kali)'));

  console.log('== 3b. Pembaruan OTOMATIS (tanpa klik) ==');
  // Pelanggaran siswa yang sudah selesai diubah menjadi 1, lalu TUNGGU tanpa menekan apa pun:
  // popup harus memperbarui sendiri (tiap 15 detik) selama masih terbuka.
  ubahDb(`UPDATE sesi_ujian SET pelanggaran=1
             WHERE ujian_id=? AND pelanggaran=3
               AND siswa_id IN (SELECT id FROM siswa WHERE nis='S-004')`, [UJ]);
  await page.waitForFunction(() => {
    const t = document.getElementById('pantauIsi').textContent;
    return (t.match(/1 kali/g) || []).length >= 1;
  }, null, { timeout: 22000 })
    .then(() => ok('daftar diperbarui otomatis tanpa menekan tombol (<= 15 detik)'))
    .catch(() => no('daftar diperbarui otomatis tanpa menekan tombol (<= 15 detik)'));

  console.log('== 4. Popup ditutup dengan Esc & tanpa galat ==');
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);
  benar('Esc menutup popup pantau', (await page.$$('#dlgPantau[open]')).length === 0);

  console.log('== 5. Layar HP (390px) ==');
  await page.setViewportSize({ width: 390, height: 844 });
  benar('tanpa luapan mendatar halaman pada 390px', (await luapan(page)) <= 1);
  await page.click('button[data-pantau]');
  await page.waitForSelector('#dlgPantau[open]');
  await page.waitForTimeout(900);
  const hp = await page.evaluate(() => {
    const d = document.getElementById('dlgPantau').getBoundingClientRect();
    return { lebar: d.width, kiri: d.left, kanan: d.right };
  });
  benar('popup pantau selebar layar HP (' + hp.lebar.toFixed(0) + 'px)', hp.lebar >= 380);
  benar('tanpa luapan mendatar pada HP saat popup terbuka', (await luapan(page)) <= 1);
  await page.keyboard.press('Escape');

  benar('tanpa galat konsol (' + galat.length + ')', galat.length === 0);

  await browser.close();
  console.log('\n== Hasil: ' + lulus + ' lulus, ' + gagal + ' gagal ==');
  process.exit(gagal === 0 ? 0 : 1);
})();
