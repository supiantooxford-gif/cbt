/**
 * CBT v1.25.0 — uji TAMPILAN halaman Log Aktivitas (Playwright).
 *
 * Dijalankan oleh check_cbt_log_ui.sh (BASE_URL menunjuk server salinan di /tmp).
 * Permintaan pemilik: *"Pada akun super admin tambahkan menu log aktifitas yang isinya sama
 * seperti pada log aktifitas di aplikasi e-PKKM."*
 */
const { chromium } = require('playwright');

const BASE = (process.env.BASE_URL || 'http://127.0.0.1:8800').replace(/\/$/, '');
const SHOT = process.env.SHOT_DIR || '/tmp/cbt_log_shot';
let pass = 0;
let fail = 0;
const ok = (m) => { pass++; console.log('  \x1b[32mOK\x1b[0m   ' + m); };
const bad = (m) => { fail++; console.log('  \x1b[31mGAGAL\x1b[0m ' + m); };
const cek = (nama, dapat, harap) => (String(dapat) === String(harap)
  ? ok(`${nama} (${dapat})`) : bad(`${nama} — harap '${harap}', dapat '${dapat}'`));
const judul = (t) => console.log('\n\x1b[1m== ' + t + ' ==\x1b[0m');

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  page.on('pageerror', (e) => galat.push('pageerror: ' + e.message));
  const luap = () => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  const rapi = (s) => String(s).replace(/\s+/g, ' ');
  const cekAdaText = (isi, cari) => cek(`memuat "${cari}"`, rapi(isi).includes(cari), true);

  judul('1. Masuk & menu Log Aktivitas');
  await page.goto(BASE + '/login.php', { waitUntil: 'load' });
  await page.fill('#username', 'admin');
  await page.fill('#password', 'admin123');
  await Promise.all([page.waitForNavigation(), page.click('.masuk-form button[type=submit]')]);
  const menu = await page.locator('aside.sidebar .nav-item span').evaluateAll((els) => els.map((e) => (e.textContent || '').trim()));
  cek('menu "Log Aktivitas" ada di sidebar Super Admin', menu.includes('Log Aktivitas'), true);
  const lencana = await page.locator('aside.sidebar .nav-item b.nav-lencana').count();
  cek('menu Log Aktivitas memakai lencana jumlah online', lencana >= 1, true);
  await Promise.all([page.waitForNavigation(), page.click('aside.sidebar a.nav-item[href="log.php"]')]);
  cek('menu Log Aktivitas membuka halamannya', /log\.php/.test(page.url()), true);
  cek('judul halaman benar', (await page.locator('.topbar-judul b').first().textContent()).includes('Log Aktivitas'), true);
  cek('menu Log Aktivitas menyala (aktif)', await page.locator('a.nav-item.on[href="log.php"]').count(), 1);

  judul('2. Bagian pengguna online');
  cek('tabel online ada', await page.locator('#tblOnline').count(), 1);
  cek('Super Admin yang baru masuk tampil online',
    (await page.locator('#tblOnline').textContent()).includes('Super Admin'), true);
  cekAdaText(await page.locator('#tblOnline').textContent(), 'baru saja');
  cek('IP tampil', /\d+\.\d+\.\d+\.\d+/.test(await page.locator('#tblOnline').textContent()), true);
  cek('peramban tampil', (await page.locator('#tblOnline').textContent()).includes('Chrome'), true);
  cek('tombol "Buang sesi lama" ada',
    await page.locator('#cardOnline button:has-text("Buang sesi lama")').count(), 1);

  judul('3. Riwayat & paginasi 10 baris');
  cek('tabel riwayat ada', await page.locator('#tblRiwayat').count(), 1);
  cek('halaman pertama memuat 10 baris', await page.locator('#tblRiwayat tbody tr').count(), 10);
  cek('tombol Selanjutnya ada', await page.locator('#btnSelanjutnya').count(), 1);
  cekAdaText(await page.locator('#cardRiwayat').textContent(), 'Menampilkan 1–10');
  await Promise.all([page.waitForNavigation(), page.click('#btnSelanjutnya')]);
  cek('halaman 2 memuat sisanya', await page.locator('#tblRiwayat tbody tr').count() > 0, true);
  cekAdaText(await page.locator('#cardRiwayat').textContent(), 'Sebelumnya');
  await page.goto(BASE + '/log.php', { waitUntil: 'load' });

  judul('4. Saringan riwayat');
  await page.selectOption('#aktivitas', 'gagal');
  await Promise.all([page.waitForNavigation(), page.locator('.saring-aksi button[type=submit]').click()]);
  const teks = await page.locator('#tblRiwayat').textContent();
  cek('saringan gagal hanya menampilkan "Gagal masuk"', teks.includes('Gagal masuk') && !teks.includes('Keluar'), true);
  cek('alasan gagal tampil', teks.includes('kata sandi salah'), true);
  await page.goto(BASE + '/log.php?cari=kepala_uji', { waitUntil: 'load' });
  cek('saringan kata kunci bekerja', (await page.locator('#tblRiwayat tbody tr').count()), 1);
  await page.goto(BASE + '/log.php', { waitUntil: 'load' });

  judul('5. Hapus satu baris riwayat');
  const sebelum = await page.locator('#tblRiwayat tbody tr').count();
  page.once('dialog', (d) => d.accept());
  await Promise.all([page.waitForNavigation(), page.locator('#tblRiwayat tbody tr').first()
    .locator('button:has-text("Hapus")').click()]);
  cekAdaText(await page.content(), 'dihapus');
  cek('jumlah baris pada halaman tidak bertambah', await page.locator('#tblRiwayat tbody tr').count() <= sebelum, true);
  cekAdaText(await page.locator('#ringkasLog').textContent(), 'Riwayat');

  judul('6. Bersihkan riwayat (konfirmasi wajib)');
  await page.fill('#konfirmasi', 'salah');
  page.once('dialog', (d) => d.accept());
  await Promise.all([page.waitForNavigation(), page.locator('#cardBersih button.btn-bahaya').first().click()]);
  cekAdaText(await page.content(), 'Ketik HAPUS untuk konfirmasi');
  cek('riwayat belum terhapus', await page.locator('#tblRiwayat tbody tr').count() > 0, true);
  cek('tabel pratinjau pembersihan ada', await page.locator('#tblBersih').count(), 1);

  judul('7. Bersihkan SELURUH riwayat');
  await page.selectOption('#mode', 'semua');
  await page.fill('#konfirmasi', 'HAPUS');
  page.once('dialog', (d) => d.accept());
  await Promise.all([page.waitForNavigation(), page.locator('#cardBersih button.btn-bahaya').last().click()]);
  cekAdaText(await page.content(), 'Seluruh riwayat dibersihkan');
  cek('tabel riwayat hilang setelah dibersihkan', await page.locator('#tblRiwayat').count(), 0);
  cekAdaText(await page.locator('#cardBersih').textContent(), 'masih kosong');

  judul('8. Tata letak & galat konsol');
  cek('tanpa luapan 1440', (await luap()) <= 0, true);
  await page.screenshot({ path: SHOT + '/cbt_log_1440.png', fullPage: true }).catch(() => {});
  await page.setViewportSize({ width: 390, height: 900 });
  await page.goto(BASE + '/log.php', { waitUntil: 'load' });
  cek('tanpa luapan 390', (await luap()) <= 0, true);
  cek('tabel riwayat tetap terbaca di HP (bisa digeser)', await page.locator('.table-wrap').count() > 0, true);
  await page.screenshot({ path: SHOT + '/cbt_log_390.png', fullPage: true }).catch(() => {});
  cek('tanpa galat konsol', galat.length, 0);
  if (galat.length) console.log('   ', galat.join(' | '));

  await browser.close();
  console.log(`\n\x1b[1mHASIL: ${pass} lulus, ${fail} gagal\x1b[0m`);
  process.exit(fail === 0 ? 0 : 1);
})();
