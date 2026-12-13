/* =====================================================================================
   Uji tampilan v1.34.0 — KOLOM "SKOR URAIAN" (hasil koreksi guru). Playwright.
   A. Halaman Daftar Nilai: judul kolom, posisi (setelah Kosong, sebelum Nilai), format
      "23 / 30", keterangan koreksi guru, tanpa luapan mendatar (1200 & 390 px).
   B. Ujian tanpa soal uraian: sel berisi "-" (bukan angka 0).
   C. Lembar cetak: kolom ada, angka sama, PDF A4 landscape 1 halaman.
   Jalankan lewat: bash check_cbt_skor_uraian_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');
const fs = require('fs');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8830';
const UJ = process.env.CBT_UJIAN || '1';
const UJ2 = process.env.CBT_UJIAN2 || '2';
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

function pdfInfo(berkas) {
  const isi = fs.readFileSync(berkas).toString('latin1');
  const mb = isi.match(/\/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]/);
  const cnt = isi.match(/\/Type\s*\/Pages[\s\S]{0,300}?\/Count\s+(\d+)/);
  return { lebar: mb ? parseFloat(mb[1]) : 0, tinggi: mb ? parseFloat(mb[2]) : 0,
    halaman: cnt ? parseInt(cnt[1], 10) : 0 };
}

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 950 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') { galat.push(m.text()); } });
  page.on('pageerror', (e) => galat.push(String(e)));

  console.log('== A. Halaman Daftar Nilai ==');
  await masuk(page, 'ahmad', 'guru123');
  await page.goto(BASE + '/hasil_ujian.php?id=' + UJ);
  const tbl = await page.evaluate(() => {
    const t = document.querySelector('.table-wrap table.tbl');
    const th = Array.from(t.querySelectorAll('thead th')).map((x) =>
      ({ t: x.textContent.trim(), x: Math.round(x.getBoundingClientRect().left) }));
    const baris = Array.from(t.querySelectorAll('tbody tr')).map((tr) => {
      const td = tr.querySelectorAll('td')[7];
      const span = td ? td.querySelector('[title]') : null;
      return {
        teks: td ? td.innerText.replace(/\s+/g, ' ').trim() : '',
        tooltip: span ? span.getAttribute('title') : '',
        tinggi: Math.round(tr.getBoundingClientRect().height),
      };
    });
    return { th, baris };
  });
  const judul = tbl.th.map((x) => x.t);
  benar('kolom "Skor Uraian" ada pada tabel (' + judul.join(', ') + ')',
    judul.indexOf('Skor Uraian') === 7);
  benar('posisi: setelah Kosong & sebelum Nilai',
    judul[6] === 'Kosong' && judul[7] === 'Skor Uraian' && judul[8] === 'Nilai');
  benar('urutan mendatar benar (x Kosong < x Skor Uraian < x Nilai)',
    tbl.th[6].x < tbl.th[7].x && tbl.th[7].x < tbl.th[8].x);
  benar('sel berformat "skor / maksimum" (' + tbl.baris[0].teks + ')',
    /^\d+(,\d+)? \/ \d+$/.test(tbl.baris[0].teks));
  benar('skor uraian siswa pertama = 23 dari 30', tbl.baris[0].teks === '23 / 30');
  benar('keterangan koreksi guru tersedia sebagai tooltip',
    /dikoreksi guru/.test(tbl.baris[0].tooltip));
  benar('angka desimal memakai koma (6,5 / 30)', tbl.baris.some((b) => b.teks === '6,5 / 30'));
  benar('baris tidak menjadi terlalu tinggi (< 100 px)',
    tbl.baris.every((b) => b.tinggi < 100));
  benar('tanpa luapan mendatar halaman (1280px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 390, height: 844 });
  benar('tanpa luapan mendatar halaman (390px)', (await luapan(page)) <= 1);
  await page.setViewportSize({ width: 1280, height: 950 });

  console.log('== B. Ujian tanpa soal uraian ==');
  await page.goto(BASE + '/hasil_ujian.php?id=' + UJ2);
  const kosong = await page.evaluate(() => {
    const t = document.querySelector('.table-wrap table.tbl');
    const judul = Array.from(t.querySelectorAll('thead th')).map((x) => x.textContent.trim());
    const td = t.querySelectorAll('tbody tr td')[7];
    const span = td ? td.querySelector('[title]') : null;
    return { judul, teks: td ? td.innerText.trim() : '', tooltip: span ? span.getAttribute('title') : '' };
  });
  benar('judul kolom tetap ada', kosong.judul.indexOf('Skor Uraian') === 7);
  benar('sel berisi "-" (bukan 0) untuk ujian tanpa uraian', kosong.teks === '-');
  benar('keterangan "tidak memiliki soal uraian" tersedia',
    /tidak memiliki soal uraian/.test(kosong.tooltip));

  console.log('== C. Lembar cetak ==');
  await page.goto(BASE + '/cetak_hasil.php?id=' + UJ);
  await page.emulateMedia({ media: 'print' });
  await page.waitForTimeout(200);
  const cetak = await page.evaluate(() => {
    const t = document.querySelector('table.sheet-tbl');
    const th = Array.from(t.querySelectorAll('thead th')).map((x) => x.textContent.trim());
    const tr = t.querySelectorAll('tbody tr')[0];
    const tds = Array.from(tr.querySelectorAll('td')).map((x) => x.innerText.replace(/\s+/g, ' ').trim());
    const sheet = document.querySelector('.sheet').getBoundingClientRect();
    return { th, tds, lebarTabel: t.getBoundingClientRect().width, lebarSheet: sheet.width };
  });
  benar('lembar cetak memuat kolom "Skor Uraian" di posisi ke-8',
    cetak.th.indexOf('Skor Uraian') === 7);
  benar('nilai sel lembar cetak "23 / 30"', cetak.tds[7] === '23 / 30');
  benar('tabel tidak melebar keluar area cetak (' + cetak.lebarTabel.toFixed(0) +
    ' <= ' + cetak.lebarSheet.toFixed(0) + ')', cetak.lebarTabel <= cetak.lebarSheet + 1);
  const berkas = '/tmp/cbt_skor_uraian_ui.pdf';
  await page.pdf({ path: berkas, preferCSSPageSize: true, printBackground: true });
  const p = pdfInfo(berkas);
  benar('PDF A4 landscape (' + p.lebar.toFixed(0) + 'x' + p.tinggi.toFixed(0) + ' pt)',
    Math.abs(p.lebar - 842) <= 3 && Math.abs(p.tinggi - 595) <= 3);
  benar('laporan tetap 1 halaman (' + p.halaman + ')', p.halaman === 1);

  await page.goto(BASE + '/cetak_hasil.php?id=' + UJ2);
  await page.emulateMedia({ media: 'print' });
  await page.waitForTimeout(200);
  const cetak2 = await page.evaluate(() => {
    const t = document.querySelector('table.sheet-tbl');
    const tr = t.querySelectorAll('tbody tr')[0];
    const tds = Array.from(tr.querySelectorAll('td')).map((x) => x.innerText.trim());
    return tds[7];
  });
  benar('lembar cetak ujian tanpa uraian: sel "-"', cetak2 === '-');

  benar('tanpa galat konsol (' + galat.length + ')', galat.length === 0);
  await browser.close();
  console.log('\n== Hasil: ' + lulus + ' lulus, ' + gagal + ' gagal ==');
  process.exit(gagal === 0 ? 0 : 1);
})();
