/* =====================================================================================
   Uji tampilan KARTU PESERTA UJIAN (Playwright) — desain v1.36.0 (pita kuning + tosca):
   - 🚨 TIDAK ADA kartu yang terpotong saat dicetak: setiap lembar = 1 halaman A4 berisi
     8 kartu (2 kolom × 4 baris), dan tidak ada kartu yang melewati tepi lembarnya.
   - Desain (persis contoh pemilik): pita KUNING (#F6CE43) bersegi miring + TOSCA (#3E97AC)
     di tepi atas & bawah, logo + nama lembaga + alamat pada bagian kuning, semester/tahun
     ajaran (putih) pada bagian tosca, FOTO bersudut bulat berbingkai tosca, judul besar
     "KARTU PESERTA UJIAN" tosca, isian "label : nilai" bergaris bawah PADAT.
   - Isi kartu TETAP sama: Nama, Jenis Kelamin, Kelas, Akun, Password (sandi tampil).
   - Barcode QR data siswa di bawah foto, di dalam kartu dan TIDAK menimpa pita bawah.
   - Isi kartu tidak meluap/bertumpuk (badan vs kaki) dan nilai tidak terpotong elipsis.
   - Jumlah halaman PDF = jumlah lembar (bukan jumlah kartu).
   Jalankan lewat: bash check_cbt_kartu_ui.sh
   ===================================================================================== */
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8941';
const MM = 96 / 25.4;                       // 1 mm dalam px CSS
const A4 = { w: 210, h: 297 };              // mm
let lulus = 0, gagal = 0;
const ok = (t) => { lulus++; console.log('  ok   ' + t); };
const no = (t) => { gagal++; console.log('  GAGAL ' + t); };
const benar = (t, k) => { k ? ok(t) : no(t); };
const dekat = (t, a, b, tol = 1.5) => benar(`${t} (${a} ≈ ${b})`, Math.abs(a - b) <= tol);

async function masuk(page, user, sandi) {
  await page.goto(BASE + '/login.php');
  await page.fill('#username', user);
  await page.fill('#password', sandi);
  await Promise.all([page.waitForNavigation(), page.click('button[type=submit]')]);
}

/** Geometri seluruh lembar + kartu dalam satuan mm, dihitung pada MEDIA CETAK. */
async function ukurCetak(page) {
  return page.evaluate(() => {
    const MM = 96 / 25.4;
    return [...document.querySelectorAll('.ku-lembar')].map((l, i) => {
      const lr = l.getBoundingClientRect();
      const kartu = [...l.querySelectorAll('.ku-kartu')].map((k) => {
        const r = k.getBoundingClientRect();
        const d = k.querySelector('.ku-dalam');
        const pitaBawah = k.querySelector('.ku-pita-bawah').getBoundingClientRect();
        const qr = k.querySelector('.ku-qr-kotak').getBoundingClientRect();
        // Isi terbawah kartu: foto/QR (kiri) atau catatan (kanan) — tidak boleh menyentuh pita bawah.
        const isiBawah = Math.max(
          k.querySelector('.ku-foto').getBoundingClientRect().bottom,
          qr.bottom,
          k.querySelector('.ku-catatan').getBoundingClientRect().bottom);
        const nilai = [...k.querySelectorAll('.ku-isian .ku-nilai')].map((e) => e.scrollWidth - e.clientWidth);
        return {
          x: (r.left - lr.left) / MM, y: (r.top - lr.top) / MM,
          w: r.width / MM, h: r.height / MM,
          kanan: (r.right - lr.left) / MM, bawah: (r.bottom - lr.top) / MM,
          luapIsi: d.scrollHeight - d.clientHeight,
          tumpang: Math.max(0, (isiBawah - pitaBawah.top) / MM),
          qrDalam: qr.bottom <= r.bottom + 0.5 && qr.right <= r.right + 0.5,
          nilaiTerpotong: nilai.filter((v) => v > 1).length,
        };
      });
      return {
        i: i + 1,
        w: lr.width / MM, h: lr.height / MM,
        jumlah: kartu.length,
        kartu,
        baris: [...new Set(kartu.map((k) => Math.round(k.y * 10) / 10))].sort((a, b) => a - b),
      };
    });
  });
}

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1000, height: 900 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  const dialogTerima = [];
  page.on('dialog', (d) => { dialogTerima.push(d.message()); d.accept(); });

  console.log('== 1. Menyiapkan sandi dari antarmuka ==');
  await masuk(page, 'operator1', 'sandi12345');
  await page.goto(BASE + '/siswa.php');
  benar('kartu "Sandi Akun untuk Dibagikan" tampil', (await page.content()).includes('Sandi Akun untuk Dibagikan'));
  await page.selectOption('#mode', 'acak');
  await page.selectOption('#lingkup', 'semua');
  await page.fill('#konfirmasi', 'SETUJUI');
  await Promise.all([
    page.waitForNavigation(),
    page.click('#cardSandiSiswa form[method=post] button[type=submit]'),
  ]);
  const setelah = await page.content();
  benar('sandi berhasil ditetapkan lewat antarmuka',
    setelah.includes('Sandi yang dapat dibagikan') || setelah.includes('sandi siswa ditetapkan'));

  console.log('== 2. Lembar A4: 8 kartu per halaman ==');
  await page.goto(BASE + '/cetak_kartu_ujian.php');
  const semuaKartu = await page.$$('.ku-kartu');
  benar('kartu terbentuk (' + semuaKartu.length + ' kartu)', semuaKartu.length >= 2);
  const jumlahLembar = (await page.$$('.ku-lembar')).length;
  benar('kartu dipecah menjadi lembar A4 (' + jumlahLembar + ' lembar untuk '
    + semuaKartu.length + ' kartu)', jumlahLembar === Math.ceil(semuaKartu.length / 8));

  const kotak = await semuaKartu[0].boundingBox();
  dekat('lebar kartu 90 mm', kotak.width / MM, 90, 0.4);
  dekat('tinggi kartu 62 mm', kotak.height / MM, 62, 0.4);

  await page.emulateMedia({ media: 'print' });
  const L = await ukurCetak(page);
  benar('lebar tiap lembar A4 (210 mm)', L.every((l) => Math.abs(l.w - A4.w) < 1));
  // Di media cetak tinggi lembar OTOMATIS (isi ±273 mm) supaya tetap 1 halaman walau peramban
  // menambahkan margin cetak sendiri; yang wajib: TIDAK lebih tinggi dari halaman A4.
  benar('tinggi tiap lembar ≤ halaman A4 (' + L.map((l) => Math.round(l.h)).join(' / ') + ' mm)',
    L.every((l) => l.h <= A4.h - 5));
  benar('setiap lembar memuat maksimal 8 kartu (' + L.map((l) => l.jumlah).join(' / ') + ')',
    L.every((l) => l.jumlah <= 8));
  benar('semua lembar berisi kartu', L.every((l) => l.jumlah > 0));
  benar('susunan kartu 2 kolom × 4 baris per lembar',
    L.every((l) => l.baris.length === Math.ceil(l.jumlah / 2)));

  console.log('== 3. 🚨 Tidak ada kartu yang terpotong / keluar lembar ==');
  const keluarBawah = L.flatMap((l) => l.kartu.filter((k) => k.bawah > l.h - 0.5));
  const keluarKanan = L.flatMap((l) => l.kartu.filter((k) => k.kanan > l.w - 0.5));
  const negatif = L.flatMap((l) => l.kartu.filter((k) => k.x < 0 || k.y < 0));
  benar('semua kartu berada DI DALAM lembar (tidak terpotong tepi)', keluarBawah.length === 0 && keluarKanan.length === 0 && negatif.length === 0);
  if (keluarBawah.length) console.log('     kartu melewati bawah: ' + JSON.stringify(keluarBawah.slice(0, 3)));
  const jarakBawah = L.map((l) => +(l.h - Math.max(...l.kartu.map((k) => k.bawah))).toFixed(1));
  benar('ada sisa ruang aman di bawah tiap lembar (' + jarakBawah.join(' / ') + ' mm)',
    jarakBawah.every((v) => v >= 6));
  const luap = L.flatMap((l) => l.kartu.filter((k) => k.luapIsi > 1));
  benar('isi kartu tidak meluap keluar kotaknya', luap.length === 0);
  const tumpang = L.flatMap((l) => l.kartu.filter((k) => k.tumpang > 0.05));
  benar('isian tidak bertumpuk dengan kaki kartu / barcode', tumpang.length === 0);
  const nilaiPotong = L.flatMap((l) => l.kartu.filter((k) => k.nilaiTerpotong > 0));
  benar('nilai isian tidak terpotong (…)', nilaiPotong.length === 0);

  console.log('== 4. Kepala kartu: logo, nama lembaga, judul, subjudul ==');
  await page.emulateMedia({ media: 'screen' });
  const kepala = await semuaKartu[0].innerText();
  benar('kepala kartu memuat nama lembaga', /MA Uji CBT/i.test(kepala));
  benar('judul "KARTU PESERTA UJIAN" tampil', kepala.includes('KARTU PESERTA UJIAN'));
  benar('subjudul semester & tahun ajaran tampil',
    kepala.includes('Semester Ganjil Tahun Ajaran 2025/2026'));
  benar('logo lembaga tercetak pada kartu', (await page.$$('.ku-logo')).length === semuaKartu.length);
  const logoTerlihat = await page.evaluate(() => {
    const i = document.querySelector('.ku-logo');
    return !!i && i.complete && i.naturalWidth > 0;
  });
  benar('berkas logo benar-benar termuat', logoTerlihat);
  const posisiKepala = await page.evaluate(() => {
    const MM = 96 / 25.4;
    const k = document.querySelector('.ku-kartu').getBoundingClientRect();
    const p = document.querySelector('.ku-pita-atas').getBoundingClientRect();
    const s = document.querySelector('.ku-sekolah').getBoundingClientRect();
    const u = document.querySelector('.ku-kepala-ujian').getBoundingClientRect();
    return { namaBawah: (s.bottom - p.bottom) / MM, ujianBawah: (u.bottom - p.bottom) / MM,
      ujianKanan: (k.right - u.right) / MM };
  });
  benar('nama lembaga tercetak di dalam pita atas (kuning)', posisiKepala.namaBawah <= 0.1);
  benar('semester/tahun ajaran tercetak di dalam pita atas (tosca)', posisiKepala.ujianBawah <= 0.1);
  benar('semester/tahun ajaran rata kanan di dalam kartu', posisiKepala.ujianKanan >= 2);

  console.log('== 5. Desain baru: pita kuning + tosca, foto sudut bulat, garis bawah padat ==');
  benar('setiap kartu punya pita kuning-tosca atas', (await page.$$('.ku-pita-atas')).length === semuaKartu.length);
  benar('setiap kartu punya pita bawah', (await page.$$('.ku-pita-bawah')).length === semuaKartu.length);
  const warnaPita = await page.$eval('.ku-pita-atas', (e) => getComputedStyle(e).backgroundColor);
  benar('pita memakai tosca rgb(62, 151, 172) (' + warnaPita + ')', warnaPita === 'rgb(62, 151, 172)');
  const warnaKuning = await page.$eval('.ku-pita-atas', (e) => getComputedStyle(e, '::before').backgroundColor);
  benar('bagian kuning rgb(246, 206, 67) (' + warnaKuning + ')', warnaKuning === 'rgb(246, 206, 67)');
  const tinggiPita = await page.evaluate(() => {
    const MM = 96 / 25.4;
    const k = document.querySelector('.ku-kartu').getBoundingClientRect();
    const a = document.querySelector('.ku-pita-atas').getBoundingClientRect();
    const b = document.querySelector('.ku-pita-bawah').getBoundingClientRect();
    return { atas: a.height / MM, bawah: b.height / MM };
  });
  dekat('pita atas 9 mm', tinggiPita.atas, 9, 0.4);
  dekat('pita bawah 4.8 mm', tinggiPita.bawah, 4.8, 0.4);
  const warnaJudul = await page.$eval('.ku-judul-kartu', (e) => getComputedStyle(e).color);
  benar('judul kartu berwarna tosca (' + warnaJudul + ')', warnaJudul === 'rgb(44, 130, 153)');
  const judulPotong = await page.$eval('.ku-judul-kartu', (e) => e.scrollWidth - e.clientWidth);
  benar('judul "KARTU PESERTA UJIAN" tidak terpotong', judulPotong <= 1);

  const ukuranFoto = await page.evaluate(() => {
    const f = document.querySelector('.ku-foto');
    const cs = getComputedStyle(f);
    const b = f.getBoundingClientRect();
    return { w: b.width, h: b.height, radius: parseFloat(cs.borderTopLeftRadius),
      border: parseFloat(cs.borderTopWidth) };
  });
  dekat('lebar foto 21 mm', ukuranFoto.w / MM, 21, 1);
  dekat('tinggi foto 29 mm', ukuranFoto.h / MM, 29, 1);
  benar('foto bersudut bulat (radius ' + Math.round(ukuranFoto.radius) + 'px), bukan bulat penuh',
    ukuranFoto.radius >= 5 && ukuranFoto.radius < ukuranFoto.w / 2 - 1);
  dekat('bingkai foto tosca 0.85 mm', ukuranFoto.border / MM, 0.85, 0.2);
  benar('setiap kartu punya kotak foto', (await page.$$('.ku-foto')).length === semuaKartu.length);
  const adaFotoImg = await page.evaluate(() => {
    const i = [...document.querySelectorAll('.ku-foto img')];
    return i.filter((e) => e.complete && e.naturalWidth > 0).length;
  });
  benar('foto siswa tercetak bila tersedia (' + adaFotoImg + ' kartu)', adaFotoImg >= 1);
  const awal = await page.$$eval('.ku-foto-awal', (n) => n.map((e) => e.textContent.trim()));
  benar('kartu tanpa foto memakai huruf awal nama (' + (awal[0] || '-') + ')',
    awal.length >= 1 && /^[A-Z]{1,2}$/.test(awal[0] || ''));

  const label = await page.$$eval('.ku-lembar:first-child .ku-kartu:first-child .ku-isian .ku-l',
    (n) => n.map((e) => e.textContent.trim()));
  const urut = ['Nama', 'Jenis Kelamin', 'Kelas', 'Akun', 'Password'];
  benar('lima isian per kartu (' + label.join(' · ') + ')', label.length === 5);
  benar('urutan isi tetap: ' + urut.join(' · '), urut.every((v, i) => label[i] === v));
  const gayaNilai = await page.$$eval('.ku-isian .ku-nilai', (n) => n.slice(0, 3).map((e) => {
    const cs = getComputedStyle(e);
    return { gaya: cs.borderBottomStyle, lebar: cs.borderBottomWidth };
  }));
  benar('nilai isian bergaris bawah PADAT (solid)',
    gayaNilai.every((g) => g.gaya === 'solid' && parseFloat(g.lebar) > 0));

  const sandiTampil = await page.$$eval('.ku-sandi', (n) => n.map((e) => e.textContent.trim()));
  benar('sandi benar-benar tercetak pada kartu (' + (sandiTampil[0] || 'kosong') + ')',
    sandiTampil.length > 0 && /^[A-Za-z0-9]{6,}$/.test(sandiTampil[0] || ''));
  benar('tidak ada kartu bertuliskan "belum disiapkan"',
    !(await page.content()).includes('belum disiapkan'));

  console.log('== 6. Barcode QR data siswa ==');
  benar('setiap kartu punya barcode QR', (await page.$$('.ku-qr-kotak svg')).length === semuaKartu.length);
  const ukuranQr = await page.$eval('.ku-qr-kotak', (e) => {
    const s = e.querySelector('svg');
    return { kotak: e.getBoundingClientRect().width, svg: s.getBoundingClientRect().width,
      viewBox: s.getAttribute('viewBox') };
  });
  dekat('kotak barcode QR 12 mm', ukuranQr.kotak / MM, 12, 1);
  benar('kode QR sendiri ≥ 10,5 mm (' + (ukuranQr.svg / MM).toFixed(1) + ' mm)',
    ukuranQr.svg / MM >= 10.5);
  benar('barcode QR berisi matriks modul (viewBox ' + ukuranQr.viewBox + ')',
    /^0 0 \d+ \d+$/.test(ukuranQr.viewBox || ''));
  benar('barcode QR berada di dalam kartu pada media cetak',
    L.flatMap((l) => l.kartu).every((k) => k.qrDalam));
  const qrDiPita = await page.evaluate(() => {
    const q = document.querySelector('.ku-qr-kotak').getBoundingClientRect();
    const p = document.querySelector('.ku-pita-bawah').getBoundingClientRect();
    return q.bottom - p.top;
  });
  benar('barcode QR tidak menimpa pita bawah (' + Math.round(qrDiPita) + 'px jarak)',
    qrDiPita <= 0);
  // Catatan kaki berada di area putih kartu → WAJIB berlatar putih (bukan transparan).
  const latarCatatan = await page.$eval('.ku-catatan', (e) => {
    const cs = getComputedStyle(e);
    return { warna: cs.backgroundColor, border: cs.borderTopWidth };
  });
  benar('catatan kaki berlatar putih (' + latarCatatan.warna + ')',
    !/rgba\(0, 0, 0, 0\)|transparent/.test(latarCatatan.warna));

  console.log('== 7. Tanpa luapan mendatar ==');
  for (const lebar of [1440, 1000, 390]) {
    await page.setViewportSize({ width: lebar, height: 900 });
    const luapan = await page.evaluate(() =>
      document.documentElement.scrollWidth - document.documentElement.clientWidth);
    benar('tanpa luapan mendatar (' + lebar + 'px)', luapan <= 1);
  }
  await page.setViewportSize({ width: 1000, height: 900 });

  console.log('== 8. Cetak Data Siswa: kolom Password ==');
  await page.goto(BASE + '/cetak_siswa.php');
  const judul = await page.$$eval('table.sheet-tbl thead th', (n) => n.map((e) => e.textContent.trim()));
  const iAkun = judul.indexOf('Akun');
  const iSandi = judul.indexOf('Password');
  benar('kolom Password ada (' + judul.length + ' kolom)', iSandi >= 0);
  benar('Password tepat setelah Akun', iSandi === iAkun + 1);
  const sandiSel = await page.$$eval('table.sheet-tbl tbody tr td', (n) =>
    n.map((e) => e.textContent.trim()).filter((t) => /^[A-Za-z0-9]{8}$/.test(t)));
  benar('sandi tampil pada kolom Password (' + (sandiSel[0] || 'kosong') + ')', sandiSel.length > 0);

  console.log('== 9. Jumlah halaman PDF = jumlah lembar ==');
  await page.goto(BASE + '/cetak_kartu_ujian.php');
  // ⚠️ WAJIB media cetak: bila emulasi masih 'screen', bilah alat & kotak keterangan ikut
  // tercetak sehingga PDF kelebihan halaman (bukan karena kartunya terpotong).
  await page.emulateMedia({ media: 'print' });
  await page.pdf({ path: '/tmp/cbt_kartu_uji.pdf', preferCSSPageSize: true, printBackground: true });
  let halaman = 0;
  try {
    const pdf = require('fs').readFileSync('/tmp/cbt_kartu_uji.pdf');
    const m = pdf.toString('latin1').match(/\/Type\s*\/Pages[\s\S]{0,200}?\/Count\s+(\d+)/);
    halaman = m ? parseInt(m[1], 10) : 0;
  } catch (e) { halaman = 0; }
  benar('jumlah halaman PDF (' + halaman + ') sama dengan jumlah lembar (' + jumlahLembar + ')',
    halaman === jumlahLembar);

  benar('dialog konfirmasi muncul saat menetapkan sandi', dialogTerima.length > 0);
  benar('tanpa galat konsol', galat.length === 0);
  if (galat.length) { console.log('     ' + galat.slice(0, 3).join(' | ')); }

  await browser.close();
  console.log(`\n  ${lulus} lulus, ${gagal} gagal`);
  process.exit(gagal === 0 ? 0 : 1);
})();
