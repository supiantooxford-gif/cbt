/* =====================================================================================
   Uji tampilan FITUR CARI NAMA LEMBAGA pada halaman "Tarik Data dari e-GURU" (v1.23.0).

   Permintaan pemilik: *"Pada yang saya tandai warna merah tambahkan fitur cari untuk
   mempercepat pencarian nama lembaga yang ingin di tarik datanya"* — kotak merah berada pada
   baris pil ringkasan (kanan), jadi kotak cari harus berada pada BARIS YANG SAMA.

   Diuji lewat layar sungguhan:
   - kotak cari sebaris dengan pil ringkasan, di sebelah kanannya, tinggi nyaman (tanpa tumpang);
   - mengetik + Enter / tombol Cari menyaringkan tabel & menampilkan "Menampilkan N dari M";
   - tombol Reset mengembalikan seluruh daftar;
   - kata kunci tanpa hasil -> keadaan kosong (bukan tabel kosong);
   - BERFUNGSI TANPA JAVASCRIPT (formulir GET biasa);
   - tanpa luapan mendatar 1440 & 390, tanpa galat konsol/permintaan gagal.

   Jalankan lewat:  bash check_cbt_cari_lembaga_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8961';
const TOTAL = 9;   // 4 lembaga fixture e-GURU + 5 lembaga tambahan pada skrip .sh

process.on('uncaughtException', (e) => {
  console.log('  GAGAL galat tak tertangkap: ' + (e && e.message ? e.message : e));
  process.exit(1);
});
process.on('unhandledRejection', (e) => {
  console.log('  GAGAL janji gagal: ' + (e && e.message ? e.message : e));
  process.exit(1);
});
let lulus = 0, gagal = 0;
const ok = (t) => { lulus++; console.log('  ok   ' + t); };
const no = (t) => { gagal++; console.log('  GAGAL ' + t); };
const cek = (t, a, b) => { String(a) === String(b) ? ok(t) : no(`${t} (dapat: ${a}, harap: ${b})`); };
const benar = (t, k) => { k ? ok(t) : no(t); };
const baris = (page) => page.$$eval('#tblEguru tbody tr', (n) => n.length);

async function masuk(page, user, sandi) {
  await page.goto(BASE + '/logout.php');
  await page.goto(BASE + '/login.php');
  await page.fill('#username', user);
  await page.fill('#password', sandi);
  await Promise.all([page.waitForNavigation(), page.click('button[type=submit]')]);
}

(async () => {
  const browser = await chromium.launch();
  const galatKonsol = [];
  const gagalMuat = [];
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const page = await ctx.newPage();
  page.on('console', (m) => { if (m.type() === 'error') galatKonsol.push(m.text()); });
  page.on('requestfailed', (r) => gagalMuat.push(r.url()));

  console.log('== 1. Kotak cari berada pada baris pil ringkasan ==');
  await masuk(page, 'admin', 'admin123');
  await page.goto(BASE + '/tarik_eguru.php');
  benar('halaman pemilih lembaga terbuka', await page.isVisible('#tblEguru'));
  benar('kotak cari #cariLembaga tampil', await page.isVisible('#cariLembaga'));
  benar('tombol Cari tampil', await page.isVisible('.tarik-cari button[type=submit]'));
  const kotak = await page.locator('#cariLembaga').boundingBox();
  const pil = await page.locator('.tarik-alat .chip-list .pil').first().boundingBox();
  benar('kotak cari sebaris dengan pil ringkasan (bukan turun ke bawahnya)',
    !!kotak && !!pil && Math.abs((kotak.y + kotak.height / 2) - (pil.y + pil.height / 2)) <= 14);
  benar('kotak cari berada di SEBELAH KANAN pil ringkasan', !!kotak && !!pil && kotak.x > pil.x + 40);
  benar('tinggi kotak cari cukup untuk diketik (' + Math.round(kotak.height) + 'px)', kotak.height >= 28);
  benar('tidak menumpuk isi lain (tidak menutupi tabel)',
    kotak.y + kotak.height <= (await page.locator('#tblEguru').boundingBox()).y);
  cek('seluruh lembaga tampil sebelum menyaring', await baris(page), TOTAL);
  benar('tanpa kata kunci tidak ada baris hasil saringan', (await page.locator('#ketCariLembaga').count()) === 0);
  benar('tanpa kata kunci tidak ada tautan Reset', (await page.locator('a[title="Hapus pencarian"]').count()) === 0);

  console.log('== 2. Menyaring dengan tombol Cari ==');
  await page.fill('#cariLembaga', 'bahrul');
  await Promise.all([page.waitForNavigation(), page.click('.tarik-cari button[type=submit]')]);
  cek('hasil saringan tinggal 1 lembaga', await baris(page), 1);
  const isiSaring = await page.textContent('#tblEguru');
  benar('lembaga yang dicari tampil', isiSaring.includes('MA. Bahrul Ulum'));
  benar('lembaga lain tidak ikut tampil', !isiSaring.includes('Mootilango') && !isiSaring.includes('Boliyohuto'));
  const ket = (await page.textContent('#ketCariLembaga')).replace(/\s+/g, ' ');
  benar('baris "Menampilkan N dari M" muncul (' + ket.slice(0, 46) + '…)',
    /Menampilkan 1 dari 9 lembaga/.test(ket));
  benar('kata kunci ditampilkan pada baris hasil saringan', ket.includes('bahrul'));
  cek('kata kunci tetap terisi pada kotak cari', await page.inputValue('#cariLembaga'), 'bahrul');
  benar('tautan Reset tersedia saat menyaring', await page.isVisible('a[title="Hapus pencarian"]'));
  benar('pil ringkasan tetap menyebut seluruh lembaga aktif',
    /9 lembaga aktif di e-GURU/.test(await page.textContent('.tarik-alat .chip-list')));

  console.log('== 3. Tombol Reset mengembalikan seluruh daftar ==');
  await Promise.all([page.waitForNavigation(), page.click('a[title="Hapus pencarian"]')]);
  cek('seluruh lembaga tampil kembali', await baris(page), TOTAL);
  cek('kotak cari kembali kosong', await page.inputValue('#cariLembaga'), '');
  benar('baris hasil saringan hilang', (await page.locator('#ketCariLembaga').count()) === 0);

  console.log('== 4. Enter pada kotak cari & huruf besar ==');
  await page.fill('#cariLembaga', 'BAHRUL');
  await Promise.all([page.waitForNavigation(), page.press('#cariLembaga', 'Enter')]);
  cek('Enter menyaringkan daftar (tidak peduli huruf besar)', await baris(page), 1);
  benar('hasil huruf besar tetap benar', (await page.textContent('#tblEguru')).includes('MA. Bahrul Ulum'));

  console.log('== 5. Dua kata (AND) & keadaan kosong ==');
  await page.goto(BASE + '/tarik_eguru.php?cari=' + encodeURIComponent('tholibiin mootilango'));
  cek('dua kata menemukan satu lembaga', await baris(page), 1);
  benar('lembaga yang memuat kedua kata tampil',
    (await page.textContent('#tblEguru')).includes('MA Sirojuth Tholibiin Mootilango'));
  await page.fill('#cariLembaga', 'zzz tidak ada');
  await Promise.all([page.waitForNavigation(), page.click('.tarik-cari button[type=submit]')]);
  benar('keadaan kosong tampil', await page.isVisible('.tarik-kosong'));
  benar('tabel lembaga tidak dicetak saat kosong', (await page.locator('#tblEguru').count()) === 0);
  const kosong = (await page.textContent('.tarik-kosong')).replace(/\s+/g, ' ');
  benar('keadaan kosong menjelaskan kata kuncinya', kosong.includes('Tidak ada lembaga yang cocok') && kosong.includes('zzz tidak ada'));
  benar('tombol "Tampilkan semua lembaga" tersedia pada keadaan kosong',
    await page.isVisible('.tarik-kosong a.btn'));
  await Promise.all([page.waitForNavigation(), page.click('.tarik-kosong a.btn')]);
  cek('tombol itu mengembalikan seluruh daftar', await baris(page), TOTAL);

  console.log('== 6. Saringan tidak merusak tombol aksi lembaga ==');
  await page.goto(BASE + '/tarik_eguru.php?cari=' + encodeURIComponent('uji cbt'));
  cek('lembaga berpasangan ditemukan lewat pencarian', await baris(page), 1);
  benar('tombol Buka tetap tersedia', await page.isVisible('#tblEguru a[href^="tarik_eguru.php?sekolah="]'));

  console.log('== 7. Kerapian layar (desktop & HP) ==');
  for (const [lebar, nama] of [[1440, 'desktop'], [390, 'HP']]) {
    await page.setViewportSize({ width: lebar, height: 900 });
    await page.goto(BASE + '/tarik_eguru.php');
    await page.waitForTimeout(250);
    const luapan = await page.evaluate(() =>
      document.documentElement.scrollWidth - document.documentElement.clientWidth);
    benar(`daftar lembaga tanpa luapan mendatar (${nama})`, luapan <= 1);
    const k = await page.locator('#cariLembaga').boundingBox();
    benar(`kotak cari tetap terlihat & di dalam layar (${nama})`, !!k && k.x >= 0 && k.x + k.width <= lebar + 1);
    const b = await page.locator('.tarik-cari button[type=submit]').boundingBox();
    benar(`tombol Cari tetap terlihat & di dalam layar (${nama})`, !!b && b.x >= 0 && b.x + b.width <= lebar + 1);
  }

  console.log('== 8. Tanpa JavaScript pun tetap bekerja (formulir GET) ==');
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.close();
  await ctx.close();
  const ctxNoJs = await browser.newContext({ viewport: { width: 1440, height: 900 }, javaScriptEnabled: false });
  const hal = await ctxNoJs.newPage();
  hal.on('requestfailed', (r) => gagalMuat.push(r.url()));
  await hal.goto(BASE + '/logout.php');
  await hal.goto(BASE + '/login.php');
  await hal.fill('#username', 'admin');
  await hal.fill('#password', 'admin123');
  await Promise.all([hal.waitForNavigation(), hal.click('button[type=submit]')]);
  await hal.goto(BASE + '/tarik_eguru.php');
  benar('halaman tetap menyaring tanpa JavaScript — kotak cari tampil', await hal.isVisible('#cariLembaga'));
  await hal.fill('#cariLembaga', 'bahrul');
  await Promise.all([hal.waitForNavigation(), hal.click('.tarik-cari button[type=submit]')]);
  cek('tanpa JavaScript pencarian tetap menyaring (1 lembaga)',
    await hal.$$eval('#tblEguru tbody tr', (n) => n.length), 1);
  benar('tanpa JavaScript baris hasil saringan tetap tampil', await hal.isVisible('#ketCariLembaga'));
  await hal.close();
  await ctxNoJs.close();

  console.log('== 9. Kebersihan ==');
  benar('tanpa galat konsol', galatKonsol.length === 0);
  if (galatKonsol.length) console.log('     ' + galatKonsol.slice(0, 3).join(' | '));
  benar('tanpa permintaan yang gagal dimuat', gagalMuat.length === 0);
  if (gagalMuat.length) console.log('     ' + gagalMuat.slice(0, 3).join(' | '));

  await browser.close();
  console.log('');
  console.log(`  LULUS: ${lulus}   GAGAL: ${gagal}`);
  process.exit(gagal === 0 ? 0 : 1);
})().catch((e) => {
  console.log('  GAGAL galat: ' + (e && e.message ? e.message : e));
  process.exit(1);
});
