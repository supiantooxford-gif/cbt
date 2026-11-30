/* =====================================================================================
   Uji TAMPILAN CBT v1.30.0 — NASKAH BANK SOAL RAPI (Playwright).

   Yang diperiksa pada peramban sungguhan (bukan hanya isi HTML):
   - huruf lembar cetak benar-benar Times New Roman dan ukuran badan 12 pt (16px),
     baris keterangan kecil 10 pt (13,33px);
   - baris keterangan (jenis | skor | mapel | guru) berada TEPAT DI ATAS tiap soal;
   - nomor soal dibuat otomatis (CSS counter) dan BENAR-BENAR tercetak 1..N pada PDF,
     dengan teks soal menjorok (indent menggantung) dan pilihan A./B./C. lebih menjorok lagi;
   - kunci jawaban, pembahasan, ringkasan kunci jawaban, dan tanda tangan guru penyusun tercetak;
   - PDF = A4 potrait, bilah alat tidak ikut tercetak;
   - tanpa luapan mendatar pada 1440 / 1000 / 390 px, tanpa galat konsol.

   Dijalankan lewat: bash check_cbt_bank_soal_rapi_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');
const { execSync } = require('child_process');
const fs = require('fs');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8951';
const PDF = process.env.PDF || '/tmp/cbt_bank_soal_rapi_ui.pdf';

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

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  page.on('pageerror', (e) => galat.push(String(e)));
  page.on('requestfailed', (r) => galat.push('gagal: ' + r.url()));

  console.log('== 1. Lembar cetak Bank Soal (guru) ==');
  await masuk(page, 'ahmad', 'guru123');
  await page.goto(BASE + '/cetak_bank_soal.php');

  const ukur = await page.evaluate(() => {
    const cs = (sel, prop) => {
      const e = document.querySelector(sel);
      return e ? getComputedStyle(e)[prop] : null;
    };
    const wadah = document.querySelector('.bank-soal');
    const wr = wadah.getBoundingClientRect();
    const soal = [...document.querySelectorAll('.bs-soal')];
    const pertama = soal[0];
    const ket = pertama.querySelector('.bs-ket');
    const teks = pertama.querySelector('.bs-teks');
    const opsi = pertama.querySelector('.bs-opsi');
    const pseudo = getComputedStyle(teks, '::before');
    return {
      font: getComputedStyle(wadah).fontFamily,
      sizeBadan: getComputedStyle(wadah).fontSize,
      sizeTeks: getComputedStyle(teks).fontSize,
      sizeKet: getComputedStyle(ket).fontSize,
      sizeOpsi: getComputedStyle(opsi).fontSize,
      padTeks: getComputedStyle(teks).paddingLeft,
      tebalJudul: getComputedStyle(document.querySelector('.bs-judul')).fontWeight,
      isiNomor: pseudo.content,
      jumlahSoal: soal.length,
      ketDiAtas: ket.getBoundingClientRect().top < teks.getBoundingClientRect().top,
      xWadah: Math.round(wr.left),
      xTeks: Math.round(teks.getBoundingClientRect().left - wr.left),
      xOpsi: Math.round(opsi.getBoundingClientRect().left - wr.left),
      adaKunci: !!pertama.querySelector('.bs-kunci'),
      adaPembahasan: document.querySelectorAll('.bs-pembahasan').length,
      barisRingkas: document.querySelectorAll('.bs-ringkas tbody tr').length,
      kolomRingkas: document.querySelectorAll('.bs-ringkas thead th').length,
      adaTtd: (document.body.textContent || '').includes('Guru Penyusun'),
    };
  });

  benar('huruf lembar cetak Times New Roman (dapat: ' + ukur.font + ')',
    /Times New Roman/.test(ukur.font || ''));
  benar('ukuran badan 12 pt = 16px (dapat: ' + ukur.sizeBadan + ')', ukur.sizeBadan === '16px');
  benar('teks soal juga 12 pt (dapat: ' + ukur.sizeTeks + ')', ukur.sizeTeks === '16px');
  benar('pilihan jawaban 12 pt (dapat: ' + ukur.sizeOpsi + ')', ukur.sizeOpsi === '16px');
  benar('baris keterangan kecil 10 pt = 13,33px (dapat: ' + ukur.sizeKet + ')',
    Math.abs(parseFloat(ukur.sizeKet) - 13.33) < 0.1);
  benar('judul naskah tebal', parseInt(ukur.tebalJudul, 10) >= 700);
  benar('nomor soal memakai pencacah otomatis (::before = ' + ukur.isiNomor + ')',
    /counter/.test(ukur.isiNomor || ''));
  benar('baris keterangan berada di ATAS teks soal', ukur.ketDiAtas);
  benar('teks soal menjorok 10 mm dari nomor (' + ukur.padTeks + ')',
    Math.abs(parseFloat(ukur.padTeks) - 37.8) <= 1.5);
  benar('nomor berada di kiri teks soal (menjorok ' + ukur.padTeks + ')', parseFloat(ukur.padTeks) > 20);
  benar('pilihan jawaban lebih menjorok dari teks soal (' + ukur.xOpsi + ' > ' + ukur.xTeks + ')',
    ukur.xOpsi > ukur.xTeks);
  benar('kunci jawaban tercetak pada tiap soal', ukur.adaKunci);
  benar('pembahasan tercetak (' + ukur.adaPembahasan + ' baris)', ukur.adaPembahasan > 0);
  benar('ringkasan kunci jawaban 2 kolom', ukur.kolomRingkas === 2);
  benar('ringkasan kunci = satu baris per soal (' + ukur.barisRingkas + ' vs ' + ukur.jumlahSoal + ')',
    ukur.barisRingkas === ukur.jumlahSoal);
  benar('blok tanda tangan "Guru Penyusun" tetap ada', ukur.adaTtd);

  console.log('== 2. Tanpa luapan mendatar (1440 / 1000 / 390) ==');
  for (const w of [1440, 1000, 390]) {
    await page.setViewportSize({ width: w, height: 900 });
    await page.waitForTimeout(120);
    const l = await luapan(page);
    benar('lebar ' + w + 'px tanpa luapan mendatar (dapat: ' + l + ')', l <= 1);
  }
  await page.setViewportSize({ width: 1440, height: 1000 });

  console.log('== 3. Hasil cetak PDF ==');
  await page.emulateMedia({ media: 'print' });
  await page.waitForTimeout(120);
  const alat = await page.evaluate(() => {
    const t = document.querySelector('.sheet-toolbar');
    return t ? getComputedStyle(t).display : '(tidak ada)';
  });
  benar('bilah alat tidak ikut tercetak (' + alat + ')', alat === 'none');
  await page.pdf({ path: PDF, format: 'A4', printBackground: true });
  benar('PDF berhasil dibuat', fs.existsSync(PDF) && fs.statSync(PDF).size > 8000);

  const info = execSync('pdfinfo ' + PDF + ' | grep -E "^Pages|^Page size"').toString();
  const halaman = parseInt((info.match(/Pages:\s+(\d+)/) || [])[1] || '0', 10);
  benar('PDF A4 potrait 595x842 pt (dapat: ' + info.replace(/\n/g, ' | ') + ')',
    /595(\.\d+)? x 842(\.\d+)?/.test(info));
  benar('PDF punya isi (' + halaman + ' halaman)', halaman >= 1);

  const teksPdf = execSync('pdftotext -layout ' + PDF + ' -').toString();
  const baris = teksPdf.split('\n');
  const cariBaris = (frag) => baris.find((b) => b.includes(frag)) || '';
  benar('judul "NASKAH ASESMEN" tercetak', /NASKAH ASESMEN/.test(teksPdf));

  // Nomor 1..N benar-benar tercetak di kiri teks soal (urutan otomatis, bukan angka tertulis)
  const pertanyaan = await page.$$eval('.bs-teks', (n) => n.map((e) => e.textContent.trim()));
  let bernomor = 0;
  pertanyaan.forEach((t, i) => {
    const b = cariBaris(t.slice(0, Math.min(24, t.length)));
    if (b && new RegExp('^\\s*' + (i + 1) + '\\.').test(b)) bernomor++;
  });
  benar('nomor ' + 1 + '..' + pertanyaan.length + ' tercetak berurutan (' + bernomor + '/' + pertanyaan.length + ')',
    pertanyaan.length > 0 && bernomor === pertanyaan.length);

  // Perbandingan kolom: teks soal dimulai setelah nomor, pilihan jawaban lebih kanan lagi
  const bSoal = cariBaris(pertanyaan[0].slice(0, 24));
  const bOpsi = baris.find((b) => /^\s+A\.\s/.test(b) || /\sA\.\s/.test(b)) || '';
  const kolom = (s) => (s.match(/^(\s*)/) || ['', ''])[1].length;
  benar('kolom pilihan A lebih kanan daripada teks soal (' + kolom(bOpsi) + ' > ' + kolom(bSoal) + ')',
    bOpsi !== '' && kolom(bOpsi) > kolom(bSoal));
  benar('baris keterangan kecil tercetak di atas soal', /Pilihan Ganda \| skor 1/.test(teksPdf));
  benar('kunci jawaban tercetak pada PDF', /Kunci Jawaban:/.test(teksPdf));
  benar('pembahasan tercetak pada PDF', /Pembahasan:/.test(teksPdf));
  benar('ringkasan kunci jawaban tercetak pada PDF', /RINGKASAN KUNCI JAWABAN/.test(teksPdf));
  benar('tanda tangan guru penyusun tercetak', /Guru Penyusun/.test(teksPdf));

  console.log('== 4. Tanpa galat konsol / permintaan gagal ==');
  benar('tanpa galat konsol (' + galat.length + ')', galat.length === 0);
  if (galat.length) console.log('        ' + galat.slice(0, 4).join('\n        '));

  await browser.close();
  console.log('\n== TAMPILAN: ' + lulus + ' lulus, ' + gagal + ' gagal ==');
  process.exit(gagal === 0 ? 0 : 1);
})();
