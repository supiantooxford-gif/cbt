/* =====================================================================================
   Uji tampilan LEMBAR CETAK ADMINISTRASI UJIAN (Playwright) — v1.22.0:
   A. DAFTAR HADIR: kop + identitas ujian, tabel No/NIS/Nama/Kelas/Tanda Tangan, kolom tanda
      tangan cukup tinggi, nama Operator dari akun, nama Pengawas diketik lalu tampil.
   B. BERITA ACARA: identitas ujian, kalimat pelaksanaan, 3 blok tanda tangan
      (Pengawas, Operator, Kepala Sekolah/Madrasah).
   C. Kedua lembar: A4 POTRAIT 1 halaman, tanpa sidebar/footer aplikasi, tanpa luapan mendatar
      (1200 & 390), bilah alat hilang saat dicetak.
   Jalankan lewat: bash check_cbt_daftar_hadir_berita_acara_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');
const fs = require('fs');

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

/** Ukuran halaman & jumlah halaman PDF hasil cetak. */
function pdfInfo(berkas) {
  const isi = fs.readFileSync(berkas).toString('latin1');
  const mb = isi.match(/\/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]/);
  const cnt = isi.match(/\/Type\s*\/Pages[\s\S]{0,300}?\/Count\s+(\d+)/);
  return {
    lebar: mb ? parseFloat(mb[1]) : 0,
    tinggi: mb ? parseFloat(mb[2]) : 0,
    halaman: cnt ? parseInt(cnt[1], 10) : 0,
  };
}

/**
 * Cetak PDF pada PERAMBAN BARU (satu tab). Chromium menghitung tata letak cetak dari keadaan
 * peramban yang sudah dipakai uji layar sebelumnya, sehingga PDF bisa berbeda halaman walau
 * halamannya sama; peramban baru membuat hasilnya sama dengan cetakan sungguhan dan dapat diulang.
 */
async function pdfBaru(url, berkas) {
  const b = await chromium.launch();
  const p = await (await b.newContext({ viewport: { width: 1000, height: 900 } })).newPage();
  await masuk(p, 'operator1', 'sandi12345');
  await p.goto(url);
  await p.pdf({ path: berkas, preferCSSPageSize: true, printBackground: true });
  await b.close();
  return pdfInfo(berkas);
}

const luapan = (page) => page.evaluate(() =>
  Math.max(0, document.documentElement.scrollWidth - document.documentElement.clientWidth));

(async () => {
  const UJ = process.env.CBT_UJIAN || '1';
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1200, height: 950 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  page.on('pageerror', (e) => galat.push(String(e)));
  page.on('requestfailed', (r) => galat.push('gagal: ' + r.url()));

  console.log('== 0. Tautan pada halaman Jadwal Asesmen & Token ==');
  await masuk(page, 'operator1', 'sandi12345');
  await page.goto(BASE + '/jadwal_token.php');
  const tautan = await page.$$eval('a', (n) => n.map((a) => ({ teks: a.textContent.trim(), href: a.getAttribute('href') })));
  const dh = tautan.find((t) => t.teks === 'Daftar Hadir');
  const ba = tautan.find((t) => t.teks === 'Berita Acara');
  benar('tombol "Daftar Hadir" ada di halaman operator', !!dh);
  benar('tombol "Berita Acara" ada di halaman operator', !!ba);
  benar('tautan Daftar Hadir menuju cetak_daftar_hadir (alamat rapi)',
    !!dh && /^cetak_daftar_hadir\?id=\d+$/.test(dh.href || ''));
  benar('tautan Berita Acara menuju cetak_berita_acara (alamat rapi)',
    !!ba && /^cetak_berita_acara\?id=\d+$/.test(ba.href || ''));
  const terlihat = await page.$$eval('.aksi-cetak a', (n) => n.filter((a) => a.offsetParent !== null).length);
  benar('kedua tombol terlihat tanpa membuka menu "Atur" (' + terlihat + ')', terlihat >= 2);
  const tinggiTombol = await page.$$eval('.aksi-cetak a', (n) => n.map((a) => a.getBoundingClientRect().height));
  benar('tombol cukup besar untuk disentuh (' + (tinggiTombol[0] || 0).toFixed(1) + 'px)',
    (tinggiTombol[0] || 0) >= 24);
  benar('tanpa luapan mendatar pada halaman operator (1200px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 844 });
  benar('tanpa luapan mendatar pada halaman operator (390px)', (await luapan(page)) <= 1);
  // Tabel lebar memang dapat digeser mendatar di HP (pola sama seperti tabel lain); yang penting
  // tombolnya dapat dicapai dengan menggeser tabel, bukan terpotong keluar halaman.
  await page.$eval('.aksi-cetak a', (el) => el.scrollIntoView({ block: 'center', inline: 'center' }));
  const tombolHp = await page.$$eval('.aksi-cetak a', (n) => n.filter((a) => {
    const r = a.getBoundingClientRect();
    return r.width > 0 && r.left >= -1 && r.right <= window.innerWidth + 1;
  }).length);
  benar('tombol dapat dicapai pada layar HP setelah tabel digeser (' + tombolHp + ')', tombolHp >= 2);
  await page.setViewportSize({ width: 1200, height: 950 });

  console.log('== 1. Daftar Hadir Peserta Ujian ==');
  await page.goto(BASE + '/cetak_daftar_hadir.php?id=' + UJ);
  benar('lembar cetak tanpa sidebar aplikasi', (await page.$$('.sidebar')).length === 0);
  benar('lembar cetak tanpa footer aplikasi', (await page.$$('.kaki')).length === 0);
  const judul = (await page.textContent('.sheet-judul')).trim();
  benar('judul "Daftar Hadir Peserta Ujian" (' + judul + ')', /daftar hadir peserta ujian/i.test(judul));
  benar('kop memuat nama sekolah', (await page.textContent('.sheet-kop')).includes('MA Uji CBT'));

  const kepala = await page.$$eval('table.dh-tbl thead th', (n) => n.map((e) => e.textContent.trim()));
  benar('kolom tabel tepat No/NIS/Nama Peserta/Kelas/Tanda Tangan (' + kepala.join('|') + ')',
    JSON.stringify(kepala) === JSON.stringify(['No', 'NIS', 'Nama Peserta', 'Kelas', 'Tanda Tangan']));

  const baris = await page.$$('table.dh-tbl tbody tr');
  benar('baris peserta terisi (' + baris.length + ')', baris.length >= 3);
  const meta = await page.textContent('.sheet-meta');
  for (const label of ['Nama Ujian', 'Mata Pelajaran', 'Jenis Ujian', 'Kelas', 'Hari/Tanggal', 'Waktu', 'Jumlah Peserta']) {
    benar('identitas memuat "' + label + '"', meta.includes(label));
  }
  benar('jumlah peserta pada identitas = jumlah baris (' + baris.length + ')',
    new RegExp('Jumlah Peserta:\\s*' + baris.length).test(meta.replace(/\s+/g, ' ')));

  // Kolom tanda tangan cukup tinggi untuk ditandatangani (>= 25px di layar).
  const tinggiTt = await page.$$eval('table.dh-tbl td.tt', (n) => n.map((e) => e.getBoundingClientRect().height));
  benar('kolom tanda tangan tinggi (' + (tinggiTt[0] || 0).toFixed(1) + 'px)', (tinggiTt[0] || 0) >= 25);

  // Nama Operator terisi otomatis dari akun; Pengawas diketik lalu tampil.
  let ttd = await page.$$eval('.sheet-sign .nama', (n) => n.map((e) => e.textContent.trim()));
  benar('nama Operator terisi otomatis (' + ttd[0] + ')', ttd[0] === 'Operator Uji');
  benar('nama Pengawas kosong berupa titik-titik saat belum diketik', /^\.+$/.test(ttd[1] || ''));
  await page.fill('#pengawas', 'Budi Santoso, S.Pd');
  await Promise.all([page.waitForNavigation(), page.click('.dh-toolbar-form button[type=submit]')]);
  const isiForm = await page.inputValue('#pengawas');
  benar('isian nama pengawas bertahan setelah ditampilkan', isiForm === 'Budi Santoso, S.Pd');
  ttd = await page.$$eval('.sheet-sign .nama', (n) => n.map((e) => e.textContent.trim()));
  benar('nama Pengawas tercetak pada blok tanda tangan (' + ttd[1] + ')', ttd[1] === 'Budi Santoso, S.Pd');
  const labelTtd = await page.$$eval('.sheet-sign > div:first-child', (n) => n.map((e) => e.textContent.trim()));
  benar('label tanda tangan = Operator & Pengawas Ujian (' + labelTtd.join(' / ') + ')',
    labelTtd.includes('Operator') && labelTtd.includes('Pengawas Ujian'));

  benar('tanpa luapan mendatar (1200px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 844 });
  benar('tanpa luapan mendatar (390px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 1200, height: 950 });

  // Bilah alat hilang saat dicetak.
  await page.emulateMedia({ media: 'print' });
  const alat = await page.$eval('.sheet-toolbar', (e) => getComputedStyle(e).display);
  benar('bilah alat tidak tercetak (display: ' + alat + ')', alat === 'none');
  await page.emulateMedia({ media: 'screen' });

  // Geometri pada MEDIA CETAK: seluruh isi harus muat dalam satu lembar A4 potrait
  // (A4 = 1122,5 px @96dpi; dikurangi margin @page 12mm atas+bawah = 2 x 45,35 px).
  await page.emulateMedia({ media: 'print' });
  await page.setViewportSize({ width: 794, height: 1123 });
  const tinggiCetak = await page.evaluate(() => document.body.getBoundingClientRect().height);
  benar('isi daftar hadir muat 1 lembar A4 (tinggi ' + tinggiCetak.toFixed(0) + 'px <= 1032px)',
    tinggiCetak <= 1032);
  await page.emulateMedia({ media: 'screen' });
  await page.setViewportSize({ width: 1200, height: 950 });

  const p1 = await pdfBaru(BASE + '/cetak_daftar_hadir.php?id=' + UJ + '&pengawas=Budi%20Santoso%2C%20S.Pd',
    '/tmp/cbt_dh_lembar.pdf');
  benar('PDF daftar hadir A4 potrait (' + p1.lebar.toFixed(0) + 'x' + p1.tinggi.toFixed(0) + ' pt)',
    Math.abs(p1.lebar - 595) <= 2 && Math.abs(p1.tinggi - 842) <= 2);
  benar('PDF daftar hadir 1 halaman (' + p1.halaman + ')', p1.halaman === 1);

  console.log('== 2. Berita Acara Pelaksanaan Ujian ==');
  await page.goto(BASE + '/cetak_berita_acara.php?id=' + UJ);
  const judul2 = (await page.textContent('.sheet-judul')).trim();
  benar('judul "Berita Acara Pelaksanaan Ujian" (' + judul2 + ')', /berita acara pelaksanaan ujian/i.test(judul2));
  benar('kop memuat nama sekolah', (await page.textContent('.sheet-kop')).includes('MA Uji CBT'));

  const identitas = await page.$$eval('table.ba-identitas tr', (n) => n.length);
  benar('tabel identitas ujian berisi 6 baris (' + identitas + ')', identitas === 6);
  const teksBa = await page.textContent('.sheet');
  for (const label of ['Nama Ujian', 'Mata Pelajaran', 'Jenis Ujian', 'Kelas', 'Hari / Tanggal',
    'Waktu', 'Jumlah Soal', 'Durasi', 'Peserta Seharusnya', 'Hadir', 'Tidak Hadir', 'Guru Mata Pelajaran']) {
    benar('identitas memuat "' + label + '"', teksBa.includes(label));
  }
  const isi = await page.$$eval('.ba-isi', (n) => n.map((e) => e.textContent.replace(/\s+/g, ' ').trim()));
  benar('kalimat pembuka "Pada hari ini"', /^Pada hari ini/.test(isi[0] || ''));
  benar('kalimat menyebut sekolah', (isi[0] || '').includes('MA Uji CBT'));
  benar('kalimat menyebut pukul mulai & selesai',
    /mulai pukul \d{2}:\d{2} sampai dengan pukul \d{2}:\d{2}/.test(isi[0] || ''));
  benar('kalimat jumlah peserta hadir/tidak hadir', /diikuti oleh \d+ peserta dari \d+ siswa/.test(isi[1] || ''));
  benar('bagian catatan kejadian ada (' + (await page.$$('.ba-garis span')).length + ' baris)',
    (await page.$$('.ba-garis span')).length === 3);
  benar('kalimat penutup berita acara', (isi[2] || '').includes('Demikian berita acara ini dibuat'));

  let sign = await page.$$eval('.sheet-sign > div:first-child', (n) => n.map((e) => e.textContent.trim()));
  benar('tiga blok tanda tangan (' + sign.join(' | ') + ')', sign.length === 3);
  benar('blok 1 = Pengawas Ujian', sign[0] === 'Pengawas Ujian');
  benar('blok 2 = Operator', sign[1] === 'Operator');
  benar('blok 3 = Kepala Sekolah/Madrasah', sign[2] === 'Kepala Sekolah/Madrasah');
  const nama = await page.$$eval('.sheet-sign .nama', (n) => n.map((e) => e.textContent.trim()));
  benar('nama Operator terisi otomatis (' + nama[1] + ')', nama[1] === 'Operator Uji');
  benar('nama Kepala dari Identitas & Pengaturan (' + nama[2] + ')', nama[2] === 'Kepala Uji');

  await page.fill('#pengawas', 'Hasan Basri');
  await Promise.all([page.waitForNavigation(), page.click('.ba-toolbar-form button[type=submit]')]);
  const nama2 = await page.$$eval('.sheet-sign .nama', (n) => n.map((e) => e.textContent.trim()));
  benar('nama Pengawas yang diketik tercetak (' + nama2[0] + ')', nama2[0] === 'Hasan Basri');

  benar('tanpa luapan mendatar (1200px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 844 });
  benar('tanpa luapan mendatar (390px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 1200, height: 950 });

  await page.emulateMedia({ media: 'print' });
  await page.setViewportSize({ width: 794, height: 1123 });
  const tinggiCetakBa = await page.evaluate(() => document.body.getBoundingClientRect().height);
  benar('isi berita acara muat 1 lembar A4 (tinggi ' + tinggiCetakBa.toFixed(0) + 'px <= 1032px)',
    tinggiCetakBa <= 1032);
  await page.emulateMedia({ media: 'screen' });
  await page.setViewportSize({ width: 1200, height: 950 });

  const p2 = await pdfBaru(BASE + '/cetak_berita_acara.php?id=' + UJ + '&pengawas=Hasan%20Basri',
    '/tmp/cbt_ba_lembar.pdf');
  benar('PDF berita acara A4 potrait (' + p2.lebar.toFixed(0) + 'x' + p2.tinggi.toFixed(0) + ' pt)',
    Math.abs(p2.lebar - 595) <= 2 && Math.abs(p2.tinggi - 842) <= 2);
  benar('PDF berita acara 1 halaman (' + p2.halaman + ')', p2.halaman === 1);

  benar('tanpa galat konsol/permintaan gagal', galat.length === 0);
  if (galat.length) { console.log('     ' + galat.slice(0, 3).join(' | ')); }

  await browser.close();
  console.log(`\n  ${lulus} lulus, ${gagal} gagal`);
  process.exit(gagal === 0 ? 0 : 1);
})();
