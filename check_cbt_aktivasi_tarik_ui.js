/* =====================================================================================
   Uji TAMPILAN penyaringan aktivasi pada halaman "Tarik Data dari e-GURU" (v1.26.0).

   Permintaan pemilik (kotak merah pada kolom NAMA SEKOLAH/MADRASAH): *"Lembaga yang masuk
   di daftar tarik data hanya sekolah yang statusnya aktif (sudah aktifasi) di e-Guru"*.
   Keputusan pemilik: yang belum/tidak lagi aktivasi DISEMBUNYIKAN semuanya, dan jumlah yang
   disembunyikan ditampilkan beserta penjelasan singkat.

   Diuji lewat layar sungguhan:
   - kotak keterangan #ketAktivasiLembaga tampil, berisi jumlah + penjelasan;
   - daftar hanya memuat lembaga yang sudah aktivasi (uji coba & masa aktif habis tidak ada);
   - pil ringkasan menyebut jumlah lembaga AKTIF;
   - kotak keterangan tidak menumpuk pil/tabel dan tetap di dalam layar (1440 & 390);
   - bekerja tanpa JavaScript (halaman PHP biasa);
   - tanpa galat konsol/permintaan gagal.

   Jalankan lewat:  bash check_cbt_aktivasi_tarik_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:9161';
const TAMPIL = 4;    // fixture: MA. Uji CBT (aktif) + MA Lembaga Uji Tanpa Isi (permanen)
                     //          + MA Al-Islam Telaga Biru (aktif) + MA. Bahrul Ulum (permanen)
const SEMBUNYI = 4;  // uji coba (2), masa aktif habis (4), uji coba (93), habis (94)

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
const rapat = (s) => String(s).replace(/\s+/g, ' ').trim();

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

  console.log('== 1. Daftar hanya memuat lembaga yang SUDAH AKTIVASI ==');
  await masuk(page, 'admin', 'admin123');
  await page.goto(BASE + '/tarik_eguru.php');
  benar('halaman pemilih lembaga terbuka', await page.isVisible('#tblEguru'));
  cek('hanya lembaga aktif yang tampil di tabel', await baris(page), TAMPIL);
  const isi = await page.textContent('#tblEguru');
  benar('lembaga aktif berjalan tampil', isi.includes('MA Al-Islam Telaga Biru'));
  benar('lembaga PERMANEN tampil', isi.includes('MA. Bahrul Ulum') && isi.includes('MA Lembaga Uji Tanpa Isi'));
  benar('lembaga masa UJI COBA tidak tampil', !isi.includes('MTsS Lain Yang Tak Terpakai') && !isi.includes('MTs Muhammadiyah Uji'));
  benar('lembaga yang masa aktifnya HABIS tidak tampil',
    !isi.includes('MA Formulir Saran Uji') && !isi.includes('MA Masa Aktif Habis'));
  benar('nama lembaga tak aktif tidak ada sama sekali di halaman',
    !(await page.content()).includes('MA Masa Aktif Habis'));

  console.log('== 2. Kotak keterangan jumlah yang disembunyikan ==');
  benar('kotak #ketAktivasiLembaga tampil', await page.isVisible('#ketAktivasiLembaga'));
  const ket = rapat(await page.textContent('#ketAktivasiLembaga'));
  benar('menyebut jumlah lembaga yang disembunyikan (' + SEMBUNYI + ')',
    new RegExp(SEMBUNYI + ' lembaga disembunyikan').test(ket));
  benar('menjelaskan bahwa hanya lembaga yang sudah aktivasi yang dimuat',
    ket.includes('hanya memuat lembaga yang sudah melakukan aktivasi'));
  benar('menjelaskan sebabnya (uji coba / masa aktif berakhir / dinonaktifkan)',
    ket.includes('masa uji coba') && ket.includes('masa aktifnya sudah berakhir') && ket.includes('dinonaktifkan'));
  benar('menjelaskan lembaga akan muncul sendiri setelah aktivasi',
    ket.includes('muncul sendiri di sini setelah melakukan aktivasi'));
  benar('ikon keterangan tampil', (await page.locator('#ketAktivasiLembaga svg.ico').count()) > 0);

  console.log('== 3. Pil ringkasan memakai jumlah lembaga AKTIF ==');
  const pil = rapat(await page.textContent('.tarik-alat .chip-list'));
  benar('pil menyebut jumlah lembaga aktif (' + TAMPIL + ')',
    new RegExp(TAMPIL + ' lembaga aktif di e-GURU').test(pil));

  console.log('== 4. Tata letak kotak keterangan ==');
  const kBox = await page.locator('#ketAktivasiLembaga').boundingBox();
  const kPil = await page.locator('.tarik-alat').boundingBox();
  const kTbl = await page.locator('#tblEguru').boundingBox();
  benar('kotak keterangan berada DI BAWAH baris pil & kotak cari', !!kBox && !!kPil && kBox.y >= kPil.y + kPil.height - 1);
  benar('kotak keterangan tidak menumpuk tabel', !!kBox && kBox.y + kBox.height <= kTbl.y + 1);
  benar('kotak keterangan selebar area isi (tidak mengerucut)', !!kBox && kBox.width >= 400);
  const isiBox = await page.locator('.tarik-aktivasi-teks').boundingBox();
  benar('teks tidak melampaui kotaknya', !!isiBox && !!kBox && isiBox.x + isiBox.width <= kBox.x + kBox.width + 1);
  benar('kotak keterangan tidak terlalu rapat ke tabel (jarak ≥ 8px)', !!kBox && kTbl.y - (kBox.y + kBox.height) >= 8);

  console.log('== 5. Pencarian tetap di dalam daftar yang aktif ==');
  await page.fill('#cariLembaga', 'bahrul');
  await Promise.all([page.waitForNavigation(), page.click('.tarik-cari button[type=submit]')]);
  cek('hasil pencarian lembaga aktif = 1', await baris(page), 1);
  benar('lembaga aktif ditemukan', (await page.textContent('#tblEguru')).includes('MA. Bahrul Ulum'));
  benar('kotak keterangan tetap tampil saat menyaring', await page.isVisible('#ketAktivasiLembaga'));
  await page.fill('#cariLembaga', 'masa aktif habis');
  await Promise.all([page.waitForNavigation(), page.click('.tarik-cari button[type=submit]')]);
  benar('lembaga tak aktif tidak dapat ditemukan lewat pencarian', await page.isVisible('.tarik-kosong'));

  console.log('== 6. Kerapian layar (desktop & HP) ==');
  for (const [lebar, nama] of [[1440, 'desktop'], [390, 'HP']]) {
    await page.setViewportSize({ width: lebar, height: 900 });
    await page.goto(BASE + '/tarik_eguru.php');
    await page.waitForTimeout(200);
    const luapan = await page.evaluate(() =>
      document.documentElement.scrollWidth - document.documentElement.clientWidth);
    benar(`tanpa luapan mendatar (${nama})`, luapan <= 1);
    const b = await page.locator('#ketAktivasiLembaga').boundingBox();
    benar(`kotak keterangan di dalam layar (${nama})`, !!b && b.x >= 0 && b.x + b.width <= lebar + 1);
  }

  console.log('== 7. Tanpa JavaScript pun tetap sama (halaman PHP biasa) ==');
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
  benar('tanpa JavaScript kotak keterangan tetap tampil', await hal.isVisible('#ketAktivasiLembaga'));
  cek('tanpa JavaScript daftar tetap tersaring', await hal.$$eval('#tblEguru tbody tr', (n) => n.length), TAMPIL);
  await hal.close();
  await ctxNoJs.close();

  console.log('== 8. Kebersihan ==');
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
