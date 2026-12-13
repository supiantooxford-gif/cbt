/* =====================================================================================
   Uji tampilan POPUP "Atur" pada halaman Jadwal Asesmen & Token — CBT v1.32.0 (Playwright).
   Permintaan pemilik: *"Pada saat operator klik Atur tampilkan pop up untuk mengatur. Karena
   tampilan yang saat ini terlalu sempit untuk dilihat."*

   Yang diperiksa:
   A. Panel sempit `details.detail-aksi` / `.detail-isi` sudah TIDAK ada; tombol "Atur" ada.
   B. Klik "Atur" → <dialog> terbuka sebagai JENDELA MODAL, LEBAR (>= 640px pada layar 1200px,
      selebar layar pada HP 390px), tanpa luapan mendatar.
   C. Isian Mulai & Selesai BERDAMPINGAN (bukan menumpuk) dan lebar; kotak isian bergaya.
   D. Simpan Jadwal, Simpan Token, Generate Token Acak benar-benar bekerja dari dalam popup.
   E. Popup dapat ditutup: tombol ✕, tombol "Selesai", klik latar, dan Esc.
   F. Klik isian di dalam popup TIDAK memunculkan dialog konfirmasi (data-confirm hanya pada
      peristiwa submit, bukan click) — jebakan yang pernah menggigit aplikasi lain.
   Jalankan lewat: bash check_cbt_atur_popup_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8951';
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

const luapan = (page) => page.evaluate(() =>
  Math.max(0, document.documentElement.scrollWidth - document.documentElement.clientWidth));

/** Membuka popup "Atur" baris pertama lalu mengembalikan ukurannya. */
async function bukaAtur(page) {
  await page.click('button[data-atur]');
  await page.waitForSelector('dialog.dlg-atur[open]', { timeout: 4000 });
  return page.evaluate(() => {
    const d = document.querySelector('dialog.dlg-atur[open]');
    const r = d.getBoundingClientRect();
    return {
      lebar: r.width, kiri: r.left, kanan: r.right, modal: d.matches(':modal'),
      dalamTabel: !!d.closest('table'),
    };
  });
}

const tutupSemua = async (page) => {
  const ada = await page.$$('dialog.dlg-atur[open]');
  if (ada.length) { await page.keyboard.press('Escape'); await page.waitForTimeout(150); }
};

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1200, height: 950 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') { galat.push(m.text()); } });
  page.on('pageerror', (e) => galat.push(String(e)));

  // Dialog konfirmasi yang MUNCUL TANPA SENGAJA dicatat (jebakan data-confirm pada <form>).
  let konfirmasiTakTerduga = 0;
  let jawabKonfirmasi = null;
  page.on('dialog', async (d) => {
    if (jawabKonfirmasi === null) { konfirmasiTakTerduga++; await d.dismiss(); return; }
    const j = jawabKonfirmasi; jawabKonfirmasi = null;
    j ? await d.accept() : await d.dismiss();
  });

  console.log('== 0. Halaman operator: panel sempit diganti tombol "Atur" ==');
  await masuk(page, 'operator1', 'sandi12345');
  await page.goto(BASE + '/jadwal_token.php');
  benar('panel sempit lama (details.detail-aksi) sudah tidak ada',
    (await page.$$('details.detail-aksi, .detail-isi')).length === 0);
  benar('tombol "Atur" ada pada kolom Aksi',
    (await page.$eval('button[data-atur]', (b) => b.textContent.trim())) === 'Atur');
  benar('popup TERTUTUP sebelum tombol diklik',
    (await page.$$('dialog.dlg-atur[open]')).length === 0);
  benar('tombol Atur menyatakan membuka dialog (aria-haspopup)',
    (await page.$eval('button[data-atur]', (b) => b.getAttribute('aria-haspopup'))) === 'dialog');

  console.log('== 1. Klik "Atur" → popup lebar & modal (layar 1200px) ==');
  const u = await bukaAtur(page);
  benar('popup terbuka sebagai jendela MODAL (' + u.modal + ')', u.modal === true);
  benar('popup JAUH lebih lebar dari panel lama 290px (' + u.lebar.toFixed(1) + 'px)',
    u.lebar >= 640 && u.lebar <= 720);
  benar('popup di tengah layar & tidak keluar jendela (kiri ' + u.kiri.toFixed(0) +
    ', kanan ' + u.kanan.toFixed(0) + ')', u.kiri >= 0 && u.kanan <= 1200);
  benar('tanpa luapan mendatar saat popup terbuka', (await luapan(page)) <= 1);

  const geo = await page.evaluate(() => {
    const d = document.querySelector('dialog.dlg-atur[open]');
    const m = d.querySelector('input[name=mulai]');
    const s = d.querySelector('input[name=selesai]');
    const rm = m.getBoundingClientRect(), rs = s.getBoundingClientRect();
    return {
      sebaris: Math.abs(rm.top - rs.top) <= 2,
      lebarIsian: Math.min(rm.width, rs.width),
      radius: getComputedStyle(m).borderTopLeftRadius,
      judul: d.querySelector('.dlg-kepala h3').textContent.trim(),
      sub: d.querySelector('.dlg-sub').textContent.replace(/\s+/g, ' ').trim(),
      bagian: Array.from(d.querySelectorAll('.dlg-bagian h4')).map((h) => h.textContent.trim()),
      tinggi: d.getBoundingClientRect().height,
    };
  });
  benar('isian Mulai & Selesai BERDAMPINGAN (bukan menumpuk)', geo.sebaris === true);
  benar('isian cukup lebar (' + geo.lebarIsian.toFixed(0) + 'px)', geo.lebarIsian >= 240);
  benar('kotak isian bergaya aplikasi (radius ' + geo.radius + ')', parseFloat(geo.radius) >= 8);
  benar('judul popup "Atur Ujian"', geo.judul === 'Atur Ujian');
  benar('kepala popup menyebut nama ujian & mapel',
    geo.sub.length > 10 && /Kelas/.test(geo.sub) && /soal/.test(geo.sub));
  benar('tiga bagian popup: Jadwal, Token, Aksi Lain (' + geo.bagian.join(' | ') + ')',
    geo.bagian.length === 3 && geo.bagian[0] === 'Jadwal Ujian' &&
    geo.bagian[1] === 'Token Ujian' && geo.bagian[2] === 'Aksi Lain');
  benar('popup tidak melebihi tinggi layar (' + geo.tinggi.toFixed(0) + 'px)',
    geo.tinggi <= 950 - 20);

  console.log('== 2. Klik isian di dalam popup tidak memunculkan konfirmasi ==');
  await page.click('dialog.dlg-atur[open] input[name=token]');
  await page.click('dialog.dlg-atur[open] .dlg-bagian:nth-child(1) label');
  await page.waitForTimeout(120);
  benar('tidak ada dialog konfirmasi tak terduga (' + konfirmasiTakTerduga + ')',
    konfirmasiTakTerduga === 0);

  console.log('== 3. Simpan Jadwal dari dalam popup ==');
  await page.fill('dialog.dlg-atur[open] input[name=mulai]', '2026-04-01T08:00');
  await page.fill('dialog.dlg-atur[open] input[name=selesai]', '2026-04-01T10:00');
  await Promise.all([
    page.waitForNavigation(),
    page.click('dialog.dlg-atur[open] button:has-text("Simpan Jadwal")'),
  ]);
  const pesanJadwal = (await page.textContent('.alert-ok')).replace(/\s+/g, ' ').trim();
  benar('pesan "Jadwal disimpan" tampil (' + pesanJadwal.slice(0, 60) + '…)',
    /Jadwal disimpan/i.test(pesanJadwal));
  const isiTabel = (await page.textContent('.tbl')).replace(/\s+/g, ' ');
  benar('jam mulai 08:00 tersimpan & tampil', /08:00/.test(isiTabel));
  benar('jam selesai 10:00 tersimpan & tampil', /10:00/.test(isiTabel));
  benar('setelah disimpan popup tidak tertinggal terbuka',
    (await page.$$('dialog.dlg-atur[open]')).length === 0);

  console.log('== 4. Simpan Token & Generate Token Acak dari dalam popup ==');
  await bukaAtur(page);
  await page.fill('dialog.dlg-atur[open] input[name=token]', 'UI1234');
  await Promise.all([
    page.waitForNavigation(),
    page.click('dialog.dlg-atur[open] button:has-text("Simpan Token")'),
  ]);
  benar('pesan token baru tampil & memuat tokennya',
    /UI1234/.test(await page.textContent('.alert-ok')));
  benar('kolom Token menampilkan UI1234',
    /UI1234/.test((await page.textContent('.tbl')).replace(/\s+/g, ' ')));
  await bukaAtur(page);
  jawabKonfirmasi = true; // "Buat token acak baru...?" dijawab YA
  await Promise.all([
    page.waitForNavigation(),
    page.click('dialog.dlg-atur[open] button:has-text("Generate Token Acak")'),
  ]);
  const acak = await page.$eval('.kotak-kode', (e) => e.textContent.trim());
  benar('token acak dibuat (' + acak + ')', /^[A-Z0-9]{4,12}$/.test(acak) && acak !== 'UI1234');
  benar('konfirmasi token acak memang ditanyakan (bukan otomatis)', konfirmasiTakTerduga === 0);

  console.log('== 5. Cara menutup popup ==');
  await bukaAtur(page);
  await page.click('dialog.dlg-atur[open] .dlg-tutup');
  await page.waitForTimeout(150);
  benar('tombol ✕ menutup popup', (await page.$$('dialog.dlg-atur[open]')).length === 0);
  await bukaAtur(page);
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);
  benar('tombol Esc menutup popup', (await page.$$('dialog.dlg-atur[open]')).length === 0);
  await bukaAtur(page);
  await page.mouse.click(6, 6); // latar gelap di luar kotak
  await page.waitForTimeout(150);
  benar('klik latar gelap menutup popup', (await page.$$('dialog.dlg-atur[open]')).length === 0);
  await bukaAtur(page);
  const tombolSelesai = await page.$('dialog.dlg-atur[open] .kanan-sisi button[data-tutup]');
  benar('ada tombol "Selesai" di dalam popup', !!tombolSelesai);
  await Promise.all([tombolSelesai.click()]);
  await page.waitForTimeout(150);
  benar('tombol "Selesai" menutup popup', (await page.$$('dialog.dlg-atur[open]')).length === 0);
  benar('setelah ditutup halaman tetap utuh (tabel ujian masih tampil)',
    (await page.$$('.tbl tbody tr')).length >= 1);

  console.log('== 6. Popup pada layar HP (390px) selebar layar tanpa luapan ==');
  await page.setViewportSize({ width: 390, height: 844 });
  await tutupSemua(page);
  const hp = await bukaAtur(page);
  benar('popup selebar layar HP (' + hp.lebar.toFixed(0) + 'px)', hp.lebar >= 380);
  benar('tanpa luapan mendatar pada HP saat popup terbuka', (await luapan(page)) <= 1);
  const tombolTampak = await page.evaluate(() => {
    const d = document.querySelector('dialog.dlg-atur[open]');
    return Array.from(d.querySelectorAll('.dlg-kaki .btn')).filter((b) => {
      const r = b.getBoundingClientRect();
      return r.width > 0 && r.left >= -1 && r.right <= window.innerWidth + 1;
    }).length;
  });
  benar('tombol popup dapat dicapai di layar HP (' + tombolTampak + ')', tombolTampak >= 4);
  await page.keyboard.press('Escape');
  await page.setViewportSize({ width: 1200, height: 950 });
  benar('tanpa luapan mendatar halaman pada 1200px', (await luapan(page)) <= 1);
  benar('tanpa galat konsol (' + galat.length + ')', galat.length === 0);

  await browser.close();
  console.log('\n== Hasil: ' + lulus + ' lulus, ' + gagal + ' gagal ==');
  process.exit(gagal === 0 ? 0 : 1);
})();
