/**
 * CBT v1.37.0 — uji TAMPILAN ALAMAT RAPI (`.php` disembunyikan) — Playwright.
 *
 * Dijalankan oleh check_cbt_rute_ui.sh (BASE_URL menunjuk salinan aplikasi di /tmp, lengkap dengan
 * prefiks `/cbt` seperti alamat publiknya).
 *
 * Permintaan pemilik: *"Apakah bisa semua alamat .php di sembunyikan agar terlihat profesional?
 * seperti aplikasi supervisi atau e-guru yang tidak muncul"*
 */
const { chromium } = require('playwright');

const BASE = (process.env.BASE_URL || 'http://127.0.0.1:8800/cbt').replace(/\/$/, '');
let pass = 0;
let fail = 0;
const ok = (m) => { pass++; console.log('  \x1b[32mOK\x1b[0m   ' + m); };
const bad = (m) => { fail++; console.log('  \x1b[31mGAGAL\x1b[0m ' + m); };
const cek = (nama, dapat, harap) => (String(dapat) === String(harap)
  ? ok(`${nama} (${dapat})`) : bad(`${nama} — harap '${harap}', dapat '${dapat}'`));
const judul = (t) => console.log('\n\x1b[1m== ' + t + ' ==\x1b[0m');
/** Bagian jalur (tanpa domain & kueri) — dipakai memeriksa alamat yang dilihat pengguna. */
const jalur = (url) => String(url).replace(/^https?:\/\/[^/]+/, '').replace(/[?#].*$/, '');

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
  const galat = [];
  const gagalMuat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  page.on('pageerror', (e) => galat.push('pageerror: ' + e.message));
  page.on('requestfailed', (r) => gagalMuat.push(r.url()));

  judul('1. Halaman masuk: alamat rapi & aset termuat');
  await page.goto(BASE + '/login', { waitUntil: 'load' });
  cek('alamat halaman masuk rapi', jalur(page.url()), '/cbt/login');
  cek('tidak ada `.php` pada alamat', /\.php/.test(page.url()), false);
  const gaya = await page.locator('.masuk-form button[type=submit]').evaluate((n) => getComputedStyle(n).borderRadius);
  cek('gaya (style.css) termuat dari alamat rapi', gaya !== '' && gaya !== '0px', true);
  cek('skrip (app.js) termuat dari alamat rapi', await page.evaluate(() => !!window.CBT_APP || typeof window.initConfirm === 'function' || !!document.querySelector('script[src^="assets/app.js"]')), true);
  cek('formulir masuk mengarah ke alamat rapi (tanpa action .php)',
    (await page.locator('.masuk-form').getAttribute('action')) === null
      || !/\.php/.test(await page.locator('.masuk-form').getAttribute('action')), true);

  judul('2. Masuk (POST) & dasbor');
  await page.fill('#username', 'operator1');
  await page.fill('#password', 'sandi12345');
  await Promise.all([page.waitForNavigation(), page.click('.masuk-form button[type=submit]')]);
  cek('setelah masuk, alamat dasbor rapi', jalur(page.url()), '/cbt/');
  cek('judul dasbor terbuka', (await page.title()).includes('Dashboard'), true);
  const menuHref = await page.locator('aside.sidebar a.nav-item').evaluateAll(
    (els) => els.map((e) => e.getAttribute('href') || ''));
  cek('SEMUA tautan sidebar tanpa `.php`', menuHref.filter((h) => /\.php/.test(h)).length, 0);
  cek('tautan sidebar tetap relatif (tanpa awalan "/")',
    menuHref.filter((h) => h.startsWith('/')).length, 0);

  judul('3. Setiap menu membuka alamat rapi (gaya & skrip ikut termuat)');
  const menuUji = ['kelas', 'mapel', 'guru', 'siswa', 'bank_soal', 'jadwal_token', 'hasil', 'pengaturan', 'akun'];
  for (const nama of menuUji) {
    await page.goto(BASE + '/', { waitUntil: 'load' });
    const tautan = page.locator(`aside.sidebar a.nav-item[href="${nama}"]`).first();
    if (await tautan.count() === 0) { bad('menu ' + nama + ' tidak ditemukan di sidebar'); continue; }
    await Promise.all([page.waitForNavigation(), tautan.click()]);
    cek('klik menu ' + nama + ' → alamat rapi', jalur(page.url()), '/cbt/' + nama);
    const sudut = await page.locator('.card').first().evaluate((n) => getComputedStyle(n).borderRadius).catch(() => '');
    cek('  gayanya termuat (kartu bersudut bulat: ' + sudut + ')', sudut !== '' && sudut !== '0px', true);
    cek('  menu ' + nama + ' menyala di sidebar',
      await page.locator(`aside.sidebar a.nav-item.on[href="${nama}"]`).count(), 1);
  }

  judul('4. Alamat lama (.php) tetap bekerja tanpa pengalihan');
  await page.goto(BASE + '/kelas.php', { waitUntil: 'load' });
  cek('kelas.php tetap 200 & memuat halaman yang sama',
    (await page.locator('.topbar-judul b').first().textContent()).includes('Kelas'), true);
  cek('kelas.php tidak dialihkan (alamat tetap .php)', jalur(page.url()), '/cbt/kelas.php');

  judul('5. Alamat bergaris miring di ujung dialihkan ke bentuk rapi');
  await page.goto(BASE + '/kelas/', { waitUntil: 'load' });
  cek('kelas/ → /cbt/kelas', jalur(page.url()), '/cbt/kelas');
  const tetapRapi = await page.locator('aside.sidebar a.nav-item.community, aside.sidebar a.nav-item').first()
    .evaluate((n) => n.getAttribute('href'));
  await Promise.all([page.waitForNavigation(), page.locator(`aside.sidebar a.nav-item[href="${tetapRapi}"]`).first().click()]);
  cek('setelah pengalihan, tautan relatif tetap benar (tanpa awalan ganda)',
    /^\/cbt\/[a-z_]+$/.test(jalur(page.url())) || jalur(page.url()) === '/cbt/', true);

  judul('6. Alamat .php baru & formulir');
  await page.goto(BASE + '/kelas', { waitUntil: 'load' });
  const aksiForm = await page.locator('form').evaluateAll((fs) => fs.map((f) => f.getAttribute('action') || ''));
  cek('formulir halaman kelas tanpa `.php`', aksiForm.filter((a) => /\.php/.test(a)).length, 0);
  const tombol = await page.locator('a[href]').evaluateAll((as) => as.map((a) => a.getAttribute('href')));
  cek('tautan halaman kelas tanpa `.php`', tombol.filter((h) => /\.php/.test(h || '')).length, 0);

  judul('7. Halaman Super Admin & potongan HTML (pantau) tetap rapi');
  await page.goto(BASE + '/logout', { waitUntil: 'load' });   // keluar dulu: /login mengalihkan bila masih masuk
  cek('keluar dari akun operator → halaman masuk rapi', jalur(page.url()), '/cbt/login');
  await page.goto(BASE + '/login', { waitUntil: 'load' });
  await page.fill('#username', 'admin');
  await page.fill('#password', 'admin123');
  await Promise.all([page.waitForNavigation(), page.click('.masuk-form button[type=submit]')]);
  cek('Super Admin masuk ke dasbor lintas sekolah', jalur(page.url()), '/cbt/');
  for (const nama of ['sekolah', 'tarik_eguru', 'log', 'jenis_ujian', 'soal_otomatis', 'logo']) {
    await page.goto(BASE + '/' + nama, { waitUntil: 'load' });
    cek('halaman ' + nama + ' terbuka pada alamat rapi', jalur(page.url()), '/cbt/' + nama);
    const isi = await page.content();
    cek('  ' + nama + ': 0 atribut tautan .php', (isi.match(/(href|action)="[^":]*\.php/g) || []).length, 0);
  }

  judul('8. Kerapian di HP 390px & galat');
  await page.setViewportSize({ width: 390, height: 844 });
  // Super Admin tanpa konteks sekolah diarahkan ke halaman Kelola Sekolah — pakai halaman itu.
  await page.goto(BASE + '/sekolah', { waitUntil: 'load' });
  cek('HP 390px: alamat tetap rapi', jalur(page.url()), '/cbt/sekolah');
  const luap = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  cek('HP 390px: tanpa luapan mendatar', luap <= 1, true);
  cek('tanpa galat konsol', galat.length, 0);
  if (galat.length) galat.slice(0, 4).forEach((g) => console.log('     · ' + g));
  cek('tanpa permintaan gagal', gagalMuat.length, 0);
  if (gagalMuat.length) gagalMuat.slice(0, 4).forEach((g) => console.log('     · ' + g));

  await browser.close();
  console.log(`\n== Hasil: ${pass} lulus, ${fail} gagal ==`);
  process.exit(fail === 0 ? 0 : 1);
})().catch((e) => { console.error('GAGAL menjalankan uji:', e.message); process.exit(1); });
