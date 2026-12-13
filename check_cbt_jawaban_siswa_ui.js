/* =====================================================================================
   Uji tampilan v1.35.0 — LIHAT JAWABAN SISWA (`jawaban_siswa.php`). Playwright.
   A. Tombol "Lihat Jawaban" pada kolom Aksi Daftar Nilai benar-benar membuka halaman jawaban
      siswa yang bersangkutan (nama di judul = nama pada baris yang diklik).
   B. Isi halaman: identitas, ringkasan, satu kartu per butir; kotak "Jawaban Siswa" & "Kunci
      Jawaban"; jawaban tiap jenis soal terbaca.
   C. Tata letak: dua kolom di layar lebar, satu kolom di HP 390px; tanpa luapan mendatar;
      tanpa galat konsol.
   D. Saringan "Salah" menyaring kartu tanpa memuat ulang seluruh halaman (tautan GET).
   Jalankan lewat: bash check_cbt_jawaban_siswa_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8860';
const SESI_A = process.env.CBT_SESI_A || '1';
const SESI_B = process.env.CBT_SESI_B || '2';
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
const luapan = (page) => page.evaluate(() =>
  Math.max(0, document.documentElement.scrollWidth - document.documentElement.clientWidth));

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 950 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') { galat.push(m.text()); } });
  page.on('pageerror', (e) => galat.push(String(e)));

  console.log('== A. Tombol "Lihat Jawaban" pada Daftar Nilai ==');
  await masuk(page, 'ahmad', 'guru123');
  await page.goto(BASE + '/hasil_ujian.php?id=' + UJ);
  // Halaman memuat BEBERAPA tabel; yang diperiksa hanya baris yang punya kolom Aksi.
  const tombolPerBaris = await page.evaluate(() =>
    Array.from(document.querySelectorAll('.table-wrap table.tbl tbody tr'))
      .filter((tr) => tr.querySelector('.aksi-nilai'))
      .map((tr) => Array.from(tr.querySelectorAll('.aksi-nilai a')).map((a) => a.textContent.trim())));
  benar('setiap baris Aksi memuat 2 tombol (Lihat Jawaban + Koreksi)',
    tombolPerBaris.length >= 1 && tombolPerBaris.every((t) => t.length === 2));
  const teksTombol = await page.$$eval('.aksi-nilai a', (n) => n.map((a) => a.textContent.trim()));
  benar('tombol pertama berlabel "Lihat Jawaban" (' + teksTombol.join(' | ') + ')',
    teksTombol[0] === 'Lihat Jawaban' && teksTombol[1] === 'Koreksi');
  const tautan = await page.$eval('.aksi-nilai a', (a) => a.getAttribute('href'));
  benar('tautan relatif ke jawaban_siswa (' + tautan + ')',
    /^jawaban_siswa\?sesi=\d+$/.test(tautan || ''));
  // Nama siswa pada baris pertama harus sama dengan nama di judul halaman tujuan.
  const namaBaris = await page.$eval('.table-wrap table.tbl tbody tr td:nth-child(2)', (td) => td.textContent.trim());
  await Promise.all([page.waitForNavigation(), page.click('.aksi-nilai a')]);
  const judul = (await page.textContent('.card-head h3')).replace(/\s+/g, ' ').trim();
  benar('klik tombol membuka halaman jawaban siswa yang sama (' + judul + ')',
    judul.indexOf(namaBaris.split(' ')[0]) >= 0 && /^Jawaban:/.test(judul));

  console.log('== B. Isi halaman jawaban ==');
  await page.goto(BASE + '/jawaban_siswa.php?sesi=' + SESI_A);
  const kartu = await page.$$eval('.jawab-kartu', (n) => n.map((k) => ({
    judul: k.querySelector('.card-head h3').textContent.trim(),
    jenis: k.querySelector('.card-head .sub').textContent.replace(/\s+/g, ' ').trim(),
    pil: (k.querySelector('.card-head .pil') || {}).textContent || '',
    chips: Array.from(k.querySelectorAll('.field-chip')).map((c) => c.textContent.trim()),
    kiri: (k.querySelector('.jawab-siswa') || {}).innerText || '',
    kanan: (k.querySelector('.jawab-kunci') || {}).innerText || '',
  })));
  benar('setiap butir punya kotak Jawaban Siswa & Kunci Jawaban',
    kartu.length >= 6 && kartu.every((k) => /jawaban siswa/i.test(k.kiri) && /kunci jawaban/i.test(k.kanan)));
  benar('kartu bernomor Soal 1..' + kartu.length,
    kartu.every((k, i) => k.judul === 'Soal ' + (i + 1)));
  benar('setiap butir menampilkan skor perolehan',
    kartu.every((k) => k.chips.some((c) => /^Skor \d+(,\d+)? \/ \d+(,\d+)?$/.test(c))));
  benar('setiap butir punya status penilaian',
    kartu.every((k) => /Benar|Salah|Kosong|Dinilai guru|Otomatis/.test(k.pil)));
  const semuaKanan = kartu.map((k) => k.kanan).join(' ');
  benar('kunci pilihan ganda tampil berhuruf', /[A-E]\. /.test(semuaKanan));
  const semuaKiri = kartu.map((k) => k.kiri).join(' ');
  benar('jawaban Benar/Salah tampil per pernyataan', /→ (Benar|Salah)/.test(semuaKiri));
  benar('jawaban menjodohkan tampil sebagai pasangan', /→ /.test(semuaKiri));
  benar('jawaban uraian tampil utuh', /klorofil/i.test(semuaKiri));
  const ringkas = (await page.textContent('.jawab-ringkas')).replace(/\s+/g, ' ');
  benar('ringkasan memuat Benar/Salah/Kosong/Skor Uraian/Pelanggaran',
    /Benar: \d+/.test(ringkas) && /Salah: \d+/.test(ringkas) && /Kosong: \d+/.test(ringkas) &&
    /Skor Uraian:/.test(ringkas) && /Pelanggaran: \d+/.test(ringkas));
  benar('identitas siswa lengkap (nama, NIS/NISN, kelas, nilai)',
    (await page.$$('.jawab-identitas')).length === 4);

  console.log('== C. Tata letak ==');
  const duaKolom = await page.$eval('.jawab-kartu .jawab-dua', (el) =>
    getComputedStyle(el).gridTemplateColumns.trim().split(/\s+/).length);
  benar('kotak jawaban & kunci berdampingan di layar lebar (' + duaKolom + ' kolom)', duaKolom === 2);
  benar('tanpa luapan mendatar (1280px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 844 });
  const satuKolom = await page.$eval('.jawab-kartu .jawab-dua', (el) =>
    getComputedStyle(el).gridTemplateColumns.trim().split(/\s+/).length);
  benar('di layar HP kotak menumpuk satu kolom (' + satuKolom + ')', satuKolom === 1);
  benar('tanpa luapan mendatar (390px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 1280, height: 950 });

  console.log('== D. Saringan ==');
  await page.goto(BASE + '/jawaban_siswa.php?sesi=' + SESI_A);
  const semuaKartu = (await page.$$('.jawab-kartu')).length;
  const nomorSalah = await page.$eval('.jawab-saring a[href*="saring=salah"]', (a) => a.textContent.trim());
  await Promise.all([page.waitForNavigation(), page.click('.jawab-saring a[href*="saring=salah"]')]);
  const kartuSalah = (await page.$$('.jawab-kartu')).length;
  const aktif = await page.$eval('.jawab-saring .btn-utama', (a) => a.textContent.trim());
  benar('saringan "Salah" mengurangi jumlah kartu (' + semuaKartu + ' → ' + kartuSalah + ')',
    kartuSalah > 0 && kartuSalah < semuaKartu);
  benar('jumlah pada tombol cocok dengan kartu yang tampil (' + nomorSalah + ')',
    nomorSalah.indexOf('(' + kartuSalah + ')') >= 0);
  benar('tombol saringan aktif ditandai (' + aktif + ')', /^Salah/.test(aktif));
  benar('tanpa luapan mendatar pada halaman tersaring', (await luapan(page)) <= 1);

  // Siswa tanpa jawaban: label "(tidak dijawab)".
  await page.goto(BASE + '/jawaban_siswa.php?sesi=' + SESI_B + '&saring=kosong');
  const kosongTeks = (await page.textContent('#utama, body')).replace(/\s+/g, ' ');
  benar('butir kosong diberi keterangan "(tidak dijawab)"', /\(tidak dijawab\)/.test(kosongTeks));

  benar('tanpa galat konsol (' + galat.length + ')', galat.length === 0);
  await browser.close();
  console.log('\n== Hasil: ' + lulus + ' lulus, ' + gagal + ' gagal ==');
  process.exit(gagal === 0 ? 0 : 1);
})();
