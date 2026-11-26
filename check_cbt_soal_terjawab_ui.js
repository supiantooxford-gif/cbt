/* =====================================================================================
   Uji PENANDA "SUDAH DIJAWAB" pada layar pengerjaan (Playwright).

   Latar belakang (bug nyata yang dilaporkan pemilik):
   "Aplikasi mengalami kendala saat siswa sudah mengerjakan soal benar salah dan menjodohkan.
    Meskipun sudah dikerjakan warna soal tidak berubah hijau dan dianggap masih belum mengerjakan."

   Penyebabnya: `ambilJawaban()` di assets/app.js membaca jumlah baris jawaban dari atribut
   `data-jumlah` pada KARTU soal, padahal atribut itu dipasang pada elemen DI DALAM kartu
   (`<div data-jumlah="…">`). Nilainya selalu 0 → jawaban benar/salah & menjodohkan tidak pernah
   terkirim ke server DAN nomor soalnya tidak pernah ditandai hijau.

   Yang diuji:
   1. Menjawab soal BENAR/SALAH → nomor soal langsung hijau (.dijawab) + penghitung bertambah;
   2. Menjawab soal MENJODOHKAN → sama;
   3. Setelah halaman dimuat ulang, jawaban benar-benar TERSIMPAN di server (pilihan masih terisi)
      dan nomor soalnya tetap hijau;
   4. Jawaban benar/salah & menjodohkan ikut dinilai saat dikumpulkan (nilai > 0 untuk butir itu).

   Jalankan lewat: bash check_cbt_soal_terjawab_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8901';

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

async function masuk(p) {
  await p.goto(BASE + '/logout.php');
  await p.goto(BASE + '/login.php');
  await p.fill('#username', 'siswa1');
  await p.fill('#password', 'siswa123');
  await Promise.all([p.waitForNavigation(), p.click('button[type=submit]')]);
}

async function bukaUjian(p) {
  await p.goto(BASE + '/ujian_siswa.php');
  const link = await p.$('a.btn-utama');
  if (!link) { throw new Error('tidak ada ujian tersedia pada salinan uji'); }
  await Promise.all([p.waitForNavigation(), link.click()]);
  if (await p.isVisible('#btnMulaiUjian')) { await p.click('#btnMulaiUjian'); }
  await p.waitForTimeout(500);
}

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 } });
  const p = await ctx.newPage();
  const galat = [];
  p.on('pageerror', (e) => galat.push('PAGEERROR: ' + e.message));
  p.on('dialog', (d) => d.accept());

  await masuk(p);
  await bukaUjian(p);

  const kartu = {};
  for (const jenis of ['pg', 'pgk', 'bs', 'jodoh', 'isian', 'uraian']) {
    const el = await p.$(`.soal-card[data-jenis="${jenis}"]`);
    benar('kartu soal jenis ' + jenis + ' tersedia', !!el);
    if (el) { kartu[jenis] = await el.getAttribute('data-soal'); }
  }
  if (!kartu.bs || !kartu.jodoh) {
    console.log('  GAGAL salinan uji tidak memuat soal benar/salah & menjodohkan');
    await browser.close();
    process.exit(1);
  }

  const navKelas = async (id) =>
    (await p.getAttribute(`.nav-grid a[data-nav="${id}"]`, 'class')) || '';
  const navWarna = async (id) =>
    (await p.$eval(`.nav-grid a[data-nav="${id}"]`, (n) => getComputedStyle(n).backgroundColor));
  const terjawab = async () => parseInt((await p.textContent('#jumlahTerjawab')) || '0', 10);
  const awal = await terjawab();

  console.log('== 0. Sebelum dijawab TIDAK ada nomor yang ditandai ==');
  // Penjaga penting: radio benar/salah yang belum dipilih tetap memiliki atribut value, sehingga
  // dulu langsung dianggap "sudah dijawab" (nomor hijau padahal belum dikerjakan).
  const navAwal = await p.$$eval('.nav-grid a.dijawab', (n) => n.map((x) => x.getAttribute('data-nav')));
  benar('belum ada nomor soal yang hijau sebelum dijawab (' + JSON.stringify(navAwal) + ')', navAwal.length === 0);
  cek('penghitung "Terjawab" mulai dari 0', awal, 0);

  console.log('== 1. Soal BENAR/SALAH ==');
  // Kartu soal diidentifikasi lewat atribut data-soal; radio bernama soal_<id>_<baris>.
  await p.click(`.soal-card[data-soal="${kartu.bs}"] .bs-baris:nth-of-type(1) .bs-pil label:has-text("Benar")`);
  await p.click(`.soal-card[data-soal="${kartu.bs}"] .bs-baris:nth-of-type(2) .bs-pil label:has-text("Salah")`);
  await p.waitForTimeout(900);
  benar('nomor soal benar/salah berwarna hijau (.dijawab)', (await navKelas(kartu.bs)).includes('dijawab'));
  const warnaBs = await navWarna(kartu.bs);
  benar('warna latar nomor benar/salah hijau muda (' + warnaBs + ')',
    warnaBs === 'rgb(232, 247, 241)');
  cek('penghitung "Terjawab" bertambah untuk benar/salah', await terjawab(), awal + 1);
  cek('label pilihan "Benar" ikut tersorot', await p.$eval(
    `.soal-card[data-soal="${kartu.bs}"] .bs-pil label.on`, (n) => n.textContent.trim()), 'Benar');

  console.log('== 2. Soal MENJODOHKAN ==');
  const pilihan = await p.$$(`.soal-card[data-soal="${kartu.jodoh}"] select`);
  benar('soal menjodohkan memuat pilihan pasangan (' + pilihan.length + ')', pilihan.length >= 2);
  await pilihan[0].selectOption({ index: 1 });
  await p.waitForTimeout(500);
  await pilihan[1].selectOption({ index: 2 });
  await p.waitForTimeout(900);
  benar('nomor soal menjodohkan berwarna hijau (.dijawab)', (await navKelas(kartu.jodoh)).includes('dijawab'));
  const warnaJodoh = await navWarna(kartu.jodoh);
  benar('warna latar nomor menjodohkan hijau muda (' + warnaJodoh + ')',
    warnaJodoh === 'rgb(232, 247, 241)');
  cek('penghitung "Terjawab" bertambah untuk menjodohkan', await terjawab(), awal + 2);

  console.log('== 3. Jawaban benar-benar TERSIMPAN (muat ulang halaman) ==');
  await p.reload();
  await p.waitForTimeout(600);
  if (await p.isVisible('#layarMasukUjian')) { await p.click('#btnMulaiUjian'); await p.waitForTimeout(400); }
  benar('pilihan benar/salah masih terisi setelah muat ulang',
    await p.isChecked(`.soal-card[data-soal="${kartu.bs}"] .bs-baris:nth-of-type(1) input[value="B"]`));
  benar('pilihan salah (baris 2) masih terisi setelah muat ulang',
    await p.isChecked(`.soal-card[data-soal="${kartu.bs}"] .bs-baris:nth-of-type(2) input[value="S"]`));
  const nilaiSelect = await p.$$eval(`.soal-card[data-soal="${kartu.jodoh}"] select`, (n) => n.map((x) => x.value));
  benar('pasangan menjodohkan masih terisi setelah muat ulang (' + JSON.stringify(nilaiSelect) + ')',
    nilaiSelect[0] !== '' && nilaiSelect[1] !== '');
  benar('nomor soal benar/salah TETAP hijau setelah muat ulang', (await navKelas(kartu.bs)).includes('dijawab'));
  benar('nomor soal menjodohkan TETAP hijau setelah muat ulang', (await navKelas(kartu.jodoh)).includes('dijawab'));
  cek('penghitung "Terjawab" bertahan setelah muat ulang', await terjawab(), awal + 2);

  console.log('== 4. Jawaban ikut DINILAI saat dikumpulkan ==');
  // Lengkapi jawaban lain supaya nilai akhirnya bisa diperiksa: pg benar (skor 1),
  // isian benar (1), uraian memuat kata kunci (4), pgk benar (2), bs & jodoh (2+2).
  await p.click(`.soal-card[data-soal="${kartu.pg}"] .opsi:has-text("96")`);
  // Pilihan ganda kompleks: kunci = opsi ke-1 & ke-2 (nilai 0 dan 1).
  for (const v of ['0', '1']) {
    await p.check(`.soal-card[data-soal="${kartu.pgk}"] input[type=checkbox][value="${v}"]`);
  }
  await p.fill(`.soal-card[data-soal="${kartu.isian}"] input[type=text]`, '9');
  await p.fill(`.soal-card[data-soal="${kartu.uraian}"] textarea`, 'panjang x lebar');
  await p.waitForTimeout(1200);
  await p.click('#btnKumpulkan');
  await p.waitForTimeout(300);
  await p.click('#btnYaKumpulkan');
  try {
    await p.waitForURL(/selesai\.php\?sesi=/, { timeout: 25000 });
  } catch (e) {
    console.log('     (waktu tunggu habis; URL: ' + p.url().replace(BASE, '') + ')');
  }
  const teksHasil = (await p.textContent('body')).replace(/\s+/g, ' ');
  benar('halaman hasil terbuka', p.url().includes('selesai.php'));
  // Skor maksimum 12 (pg 1 + pgk 2 + bs 2 + jodoh 2 + isian 1 + uraian 4).
  const skor = (teksHasil.match(/(?:Nilai|Skor)\D{0,20}(\d+(?:[.,]\d+)?)/) || [])[1] || '';
  benar('nilai akhir memuat angka (' + skor + ')', skor !== '');
  const angka = parseFloat(String(skor).replace(',', '.'));
  benar('nilai > 0 (jawaban benar/salah & menjodohkan dinilai, bukan dianggap kosong)', angka > 0);
  benar('nilai 100 karena seluruh jawaban benar', Math.round(angka) === 100);
  benar('tidak ada galat JavaScript di layar ujian', galat.length === 0);

  await browser.close();
  console.log('');
  console.log(`  ${lulus} lulus, ${gagal} gagal`);
  process.exit(gagal === 0 ? 0 : 1);
})();
