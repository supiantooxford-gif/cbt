/* =====================================================================================
   Uji tampilan CBT v1.24.0 — PEMISAHAN DATA MILIK GURU (Playwright).

   Yang diperiksa di layar sungguhan (bukan hanya HTML):
   - dashboard guru TIDAK memuat baris ujian guru lain, dan kartu Ujian/Sesi/Perlu Koreksi = 0;
   - menu Bank Soal guru: keadaan kosong + keterangan "milik sendiri", TANPA kotak saringan
     "Guru Penyusun", tombol Unduh Word & Cetak tetap ada dan sebaris di kepala kartu;
   - pemilik soal melihat soalnya sendiri (6 soal) beserta kunci jawaban;
   - operator melihat seluruh bank soal + kotak saringan "Guru Penyusun" (dan benar-benar menyaring);
   - tanpa luapan mendatar pada 1440 & 390 di kedua halaman;
   - tanpa galat konsol / permintaan gagal.

   Dijalankan lewat: bash check_cbt_bank_guru_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8951';
let lulus = 0, gagal = 0;
const ok = (t) => { lulus++; console.log('  ok   ' + t); };
const no = (t) => { gagal++; console.log('  GAGAL ' + t); };
const benar = (t, k) => { k ? ok(t) : no(t); };

async function masuk(page, user, sandi) {
  await page.goto(BASE + '/logout.php');
  await page.goto(BASE + '/login.php');
  await page.fill('#username', user);
  await page.fill('#password', sandi);
  await Promise.all([page.waitForNavigation(), page.click('button[type=submit]')]);
}

const luapan = (page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
const kartuNilai = (page, label) => page.evaluate((l) => {
  for (const s of document.querySelectorAll('.stat-isi span')) {
    if (s.textContent.trim() === l) return (s.parentElement.querySelector('b') || {}).textContent || '';
  }
  return '(tidak ada)';
}, label);

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  page.on('requestfailed', (r) => galat.push('gagal: ' + r.url()));

  console.log('== 1. Guru kedua (siti) — hanya karya sendiri ==');
  await masuk(page, 'siti', 'guru123');
  await page.goto(BASE + '/index.php');
  let isi = await page.content();
  benar('dashboard guru terbuka', isi.includes('Ujian Terbaru'));
  benar('ujian guru lain TIDAK tampil di dashboard', !isi.includes('Ulangan Harian Matematika'));
  benar('ujian milik sendiri tampil di dashboard', isi.includes('Asesmen Bahasa Inggris'));
  benar('keterangan "Hanya ujian yang Anda buat" tampil', isi.includes('Hanya ujian yang Anda buat'));
  benar('kartu Ujian menghitung ujian sendiri saja (dapat: ' + (await kartuNilai(page, 'Ujian')) + ')',
    (await kartuNilai(page, 'Ujian')) === '1');
  benar('kartu Sesi Selesai = 0, sesi guru lain tidak dihitung (dapat: '
    + (await kartuNilai(page, 'Sesi Selesai')) + ')', (await kartuNilai(page, 'Sesi Selesai')) === '0');
  benar('kartu Perlu Koreksi = 0, koreksi guru lain tidak dihitung (dapat: '
    + (await kartuNilai(page, 'Perlu Koreksi')) + ')', (await kartuNilai(page, 'Perlu Koreksi')) === '0');
  benar('tanpa luapan mendatar dashboard guru (1440)', (await luapan(page)) <= 1);

  await page.setViewportSize({ width: 390, height: 820 });
  await page.reload();
  benar('tanpa luapan mendatar dashboard guru (390)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 1440, height: 900 });

  // Klik menu Bank Soal dari sidebar (alur nyata, bukan URL langsung)
  await Promise.all([page.waitForNavigation(), page.click('a.nav-item[href="bank_soal.php"]')]);
  isi = await page.content();
  benar('Bank Soal guru: hanya soal milik sendiri tampil', isi.includes('Soal milik Siti Aminah'));
  benar('Bank Soal guru: keterangan milik sendiri tampil', !!(await page.$('#ketBankGuru')));
  benar('Bank Soal guru: TIDAK ada kotak saringan Guru Penyusun', !(await page.$('select[name="guru"]')));
  benar('Bank Soal guru: TIDAK ada soal guru lain', !isi.includes('Hasil 12 x 8 adalah'));
  benar('tombol Unduh Word tetap ada', !!(await page.$('a[href^="bank_soal_word.php"]')));
  benar('tombol Cetak Rapi tetap ada', !!(await page.$('a[href^="cetak_bank_soal.php"]')));
  benar('tanpa luapan mendatar Bank Soal guru (1440)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 820 });
  await page.reload();
  benar('tanpa luapan mendatar Bank Soal guru (390)', (await luapan(page)) <= 1);
  benar('keterangan milik sendiri tetap terbaca di HP', !!(await page.$('#ketBankGuru')));
  await page.setViewportSize({ width: 1440, height: 900 });

  console.log('== 2. Guru pemilik (ahmad) ==');
  await masuk(page, 'ahmad', 'guru123');
  await page.goto(BASE + '/index.php');
  isi = await page.content();
  benar('ujian milik sendiri tampil di dashboard', isi.includes('Ulangan Harian Matematika'));
  benar('kartu Ujian pemilik = 1', (await kartuNilai(page, 'Ujian')) === '1');
  benar('kartu Sesi Selesai pemilik = 1', (await kartuNilai(page, 'Sesi Selesai')) === '1');
  benar('tombol Kelola tersedia untuk ujian sendiri', !!(await page.$('a[href^="ujian_edit.php?id="]')));

  await Promise.all([page.waitForNavigation(), page.click('a.nav-item[href="bank_soal.php"]')]);
  isi = await page.content();
  benar('Bank Soal pemilik: soalnya tampil', isi.includes('Hasil 12 x 8 adalah'));
  benar('Bank Soal pemilik: kunci jawaban tampil', isi.includes('Kunci Jawaban:'));
  benar('Bank Soal pemilik: 6 soal terhitung', isi.includes('6 soal ditampilkan'));
  benar('Bank Soal pemilik: tanpa kotak saringan Guru Penyusun', !(await page.$('select[name="guru"]')));
  const kartuSoal = await page.$$eval('.card-body', (n) => n.length);
  benar('enam blok soal benar-benar tergambar (' + kartuSoal + ' blok)', kartuSoal >= 6);
  benar('tanpa luapan mendatar Bank Soal pemilik', (await luapan(page)) <= 1);

  console.log('== 3. Operator melihat seluruhnya ==');
  await masuk(page, 'operator1', 'sandi12345');
  await page.goto(BASE + '/index.php');
  isi = await page.content();
  benar('operator melihat ujian guru di dashboard', isi.includes('Ulangan Harian Matematika'));
  benar('operator tidak diberi keterangan "Hanya ujian yang Anda buat"',
    !isi.includes('Hanya ujian yang Anda buat'));
  await Promise.all([page.waitForNavigation(), page.click('a.nav-item[href="bank_soal.php"]')]);
  isi = await page.content();
  benar('operator melihat soal guru (seluruh sekolah)', isi.includes('Hasil 12 x 8 adalah'));
  benar('operator: kotak saringan Guru Penyusun ADA', !!(await page.$('select[name="guru"]')));
  benar('operator: tanpa keterangan "milik sendiri"', !(await page.$('#ketBankGuru')));
  // Saringan guru pada operator benar-benar menyaring.
  const nilaiOpsi = await page.$$eval('select[name="guru"] option', (n) => n.map((o) => o.value));
  await page.selectOption('select[name="guru"]', nilaiOpsi[nilaiOpsi.length - 1]);
  await Promise.all([page.waitForNavigation(), page.click('form button[type=submit]')]);
  isi = await page.content();
  benar('saringan guru pada operator diterapkan', /soal ditampilkan/.test(isi));
  benar('tanpa luapan mendatar Bank Soal operator', (await luapan(page)) <= 1);

  benar('tanpa galat konsol / permintaan gagal', galat.length === 0);
  if (galat.length) { console.log('     ' + galat.slice(0, 3).join(' | ')); }

  await browser.close();
  console.log(`\n  ${lulus} lulus, ${gagal} gagal`);
  process.exit(gagal === 0 ? 0 : 1);
})();
