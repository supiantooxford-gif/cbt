/* =====================================================================================
   Uji tampilan CBT v1.31.0 — KOLOM KELAS (Hasil & Analisis) + SARINGAN KELAS (Bank Soal).

   Yang diperiksa di layar sungguhan (bukan hanya HTML):
   - pada tabel Rekap Hasil Ujian ada kolom "Kelas" yang benar-benar berada DI ANTARA kolom
     "Soal" dan "Peserta" (diukur dari posisi x judul kolom), dan isinya kelas sasaran ujian;
   - ujian tanpa kelas sasaran menampilkan "-" pada kolom itu;
   - pada Bank Soal, kotak saringan "Kelas" berada TEPAT DI BAWAH kotak "Cari Pertanyaan /
     Pembahasan" (sesuai kotak merah pemilik) dan benar-benar menyaring daftar soal, termasuk
     keadaan kosong untuk kelas yang belum punya ujian;
   - tombol Unduh Word membawa saringan kelas yang aktif;
   - tanpa luapan mendatar pada 1440 & 390, tanpa galat konsol.

   Dijalankan lewat: bash check_cbt_kelas_bank_hasil_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8952';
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

/** x (tengah) judul kolom tabel rekap berdasarkan teksnya. */
const kolomX = (page, judul) => page.evaluate((j) => {
  for (const th of document.querySelectorAll('table.tbl thead th')) {
    if (th.textContent.trim().toLowerCase() === j.toLowerCase()) {
      const r = th.getBoundingClientRect();
      return Math.round(r.left + r.width / 2);
    }
  }
  return null;
}, judul);

/** Nilai sel Kolom "Kelas" untuk baris ujian berjudul tertentu. */
const selKelas = (page, judulUjian) => page.evaluate((j) => {
  const ths = [...document.querySelectorAll('table.tbl thead th')];
  const idx = ths.findIndex((th) => th.textContent.trim().toLowerCase() === 'kelas');
  if (idx < 0) return '(tidak ada kolom)';
  for (const tr of document.querySelectorAll('table.tbl tbody tr')) {
    if (tr.textContent.includes(j)) {
      const td = tr.children[idx];
      return td ? td.textContent.trim() : '(sel tidak ada)';
    }
  }
  return '(baris tidak ada)';
}, judulUjian);

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 950 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  page.on('requestfailed', (r) => galat.push('gagal: ' + r.url()));

  console.log('== 1. Rekap Hasil Ujian — kolom Kelas ==');
  await masuk(page, 'operator1', 'sandi12345');
  await page.goto(BASE + '/hasil.php');
  let isi = await page.content();
  benar('halaman Hasil & Analisis terbuka', isi.includes('Rekap Hasil Ujian'));

  const xSoal = await kolomX(page, 'Soal');
  const xKelas = await kolomX(page, 'Kelas');
  const xPeserta = await kolomX(page, 'Peserta');
  benar('judul kolom Kelas ada', xKelas !== null);
  benar('kolom Kelas berada DI ANTARA Soal dan Peserta (x: ' + xSoal + ' < ' + xKelas + ' < ' + xPeserta + ')',
    xSoal !== null && xKelas !== null && xPeserta !== null && xSoal < xKelas && xKelas < xPeserta);
  benar('kelas sasaran tampil sebaris: "VII-A, VII-B" (dapat: ' + (await selKelas(page, 'Ulangan Harian Matematika')) + ')',
    (await selKelas(page, 'Ulangan Harian Matematika')) === 'VII-A, VII-B');
  benar('ujian kelas VII-B saja tampil "VII-B" (dapat: ' + (await selKelas(page, 'Asesmen Khusus Kelas B')) + ')',
    (await selKelas(page, 'Asesmen Khusus Kelas B')) === 'VII-B');
  benar('ujian tanpa kelas sasaran tampil "-" (dapat: ' + (await selKelas(page, 'Asesmen Tanpa Kelas')) + ')',
    (await selKelas(page, 'Asesmen Tanpa Kelas')) === '-');
  benar('tanpa luapan mendatar Hasil & Analisis (1440)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 820 });
  await page.reload();
  benar('tanpa luapan mendatar Hasil & Analisis (390)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 1440, height: 950 });

  console.log('== 2. Bank Soal — saringan Kelas ==');
  await masuk(page, 'operator1', 'sandi12345');
  await Promise.all([page.waitForNavigation(), page.click('a.nav-item[href="bank_soal"]')]);
  isi = await page.content();
  benar('halaman Bank Soal terbuka', isi.includes('Kumpulan Soal'));
  benar('kotak saringan Kelas ada', !!(await page.$('select[name="kelas"]')));
  benar('tanpa saringan: 9 soal ditampilkan', isi.includes('9 soal ditampilkan'));

  const kotakCari = await page.$('input[name="cari"]');
  const kotakKelas = await page.$('select[name="kelas"]');
  const bCari = await kotakCari.boundingBox();
  const bKelas = await kotakKelas.boundingBox();
  benar('kotak Kelas berada DI BAWAH kotak cari (y: ' + Math.round(bCari.y) + ' → ' + Math.round(bKelas.y) + ')',
    bKelas.y > bCari.y + 10);
  benar('jarak kotak Kelas wajar (≤ 140px di bawah kotak cari)', bKelas.y - bCari.y <= 140);
  benar('kotak Kelas selebar kolom formulir', Math.abs(bKelas.width - bCari.width) <= 2);

  // Saring kelas VII-B lewat layar (pilih + Terapkan)
  await page.selectOption('select[name="kelas"]', { label: 'VII-B' });
  await Promise.all([page.waitForNavigation(), page.click('button[type=submit]')]);
  isi = await page.content();
  benar('saringan VII-B: 7 soal ditampilkan', isi.includes('7 soal ditampilkan'));
  benar('saringan VII-B: soal kelas B tampil', isi.includes('Soal khusus kelas B'));
  benar('saringan VII-B: soal kelas A & tanpa kelas TIDAK tampil',
    !isi.includes('Soal milik Siti Aminah') && !isi.includes('Soal tanpa kelas sasaran'));
  benar('pilihan VII-B tetap terpilih setelah menyaring',
    (await page.$eval('select[name="kelas"]', (el) => el.options[el.selectedIndex].text.trim())) === 'VII-B');
  benar('tombol Unduh Word membawa saringan kelas',
    ((await page.getAttribute('a[href^="bank_soal_word"]', 'href')) || '').includes('kelas='));

  // Kelas tanpa ujian → keadaan kosong
  await page.selectOption('select[name="kelas"]', { label: 'VII-C' });
  await Promise.all([page.waitForNavigation(), page.click('button[type=submit]')]);
  isi = await page.content();
  benar('kelas tanpa ujian: 0 soal ditampilkan', isi.includes('0 soal ditampilkan'));
  benar('kelas tanpa ujian: keadaan kosong tampil', isi.includes('Belum ada soal pada saringan ini'));

  // Reset mengembalikan seluruh soal
  await Promise.all([page.waitForNavigation(), page.click('a.btn[href="bank_soal"]')]);
  isi = await page.content();
  benar('tombol Reset mengembalikan seluruh soal', isi.includes('9 soal ditampilkan'));
  benar('tanpa luapan mendatar Bank Soal (1440)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 820 });
  await page.reload();
  benar('tanpa luapan mendatar Bank Soal (390)', (await luapan(page)) <= 1);

  console.log('== 3. Akun guru — kolom Kelas & saringan Kelas ==');
  await page.setViewportSize({ width: 1440, height: 950 });
  await masuk(page, 'siti', 'guru123');
  await page.goto(BASE + '/hasil.php');
  benar('guru melihat kolom Kelas', (await kolomX(page, 'Kelas')) !== null);
  benar('guru: ujian sendiri menampilkan kelasnya (dapat: ' + (await selKelas(page, 'Asesmen Milik Siti')) + ')',
    (await selKelas(page, 'Asesmen Milik Siti')) === 'VII-A');
  benar('guru: ujian guru lain tidak tampil di rekap', !(await page.content()).includes('Asesmen Khusus Kelas B'));
  await page.goto(BASE + '/bank_soal.php?kelas=1');
  isi = await page.content();
  benar('guru: saringan kelas tetap hanya soal miliknya', isi.includes('Soal milik Siti Aminah')
    && !isi.includes('Hasil 12 x 8 adalah'));

  benar('tanpa galat konsol / permintaan gagal', galat.length === 0);
  if (galat.length) console.log('    ' + galat.slice(0, 4).join(' | '));

  await browser.close();
  console.log('\n  LULUS: ' + lulus + '   GAGAL: ' + gagal);
  process.exit(gagal === 0 ? 0 : 1);
})();
