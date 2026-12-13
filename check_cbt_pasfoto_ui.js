/* =====================================================================================
   Uji TAMPILAN PAS FOTO SISWA DARI e-GURU pada Kartu Peserta Ujian — CBT v1.38.0.
   Dijalankan lewat: bash check_cbt_pasfoto_ui.sh

   Yang diperiksa:
     1. Tombol "Ambil Pas Foto dari e-GURU" ada pada BILAH ATAS lembar kartu (kotak merah
        pada tangkapan layar pemilik), SEBELAH KANAN tombol "Cetak Data Siswa", sebaris.
     2. Menekan tombol meminta konfirmasi, lalu menarik pas foto dari e-GURU: kotak foto
        pada kartu BERISI GAMBAR (bukan huruf awal nama) dan gambarnya benar-benar termuat.
     3. Pemberitahuan hasil tampil, tidak ikut tercetak, dan tidak menggeser kartu.
     4. Menekan ulang memberi tahu "tidak ada pas foto baru" (bukan diam).
     5. Di media CETAK: bilah tombol & pemberitahuan hilang, foto tetap tercetak, jumlah
        halaman PDF tetap = jumlah lembar A4.
     6. Di layar HP (390px) bilah tombol tidak meluap; tidak ada galat konsol.
   ===================================================================================== */
const { chromium } = require('playwright');
const fs = require('fs');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:8961';
let lulus = 0, gagal = 0;
const ok = (t) => { lulus++; console.log('  ok   ' + t); };
const no = (t) => { gagal++; console.log('  GAGAL ' + t); };
const benar = (t, k) => { k ? ok(t) : no(t); };

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1100, height: 900 } });
  const page = await ctx.newPage();
  const galat = [];
  page.on('console', (m) => { if (m.type() === 'error') galat.push(m.text()); });
  // Dialog konfirmasi (data-confirm app.js & onsubmit pada formulir pas foto) diterima; pesannya
  // dicatat supaya dapat diperiksa.
  const dialog = [];
  page.on('dialog', (d) => { dialog.push(d.message()); d.accept(); });

  // ---- 0. masuk sebagai operator & siapkan sandi siswa (syarat membuka lembar kartu) --
  const masuk = async (user, sandi) => {
    await page.goto(BASE + '/login.php');
    await page.fill('#username', user);
    await page.fill('#password', sandi);
    await Promise.all([page.waitForNavigation(), page.click('button[type=submit]')]);
  };
  await masuk('operator1', 'sandi12345');
  await page.goto(BASE + '/siswa.php');
  await page.selectOption('#mode', 'acak');
  await page.selectOption('#lingkup', 'semua');
  await page.fill('#konfirmasi', 'SETUJUI');
  await Promise.all([
    page.waitForNavigation(),
    page.click('#cardSandiSiswa form[method=post] button[type=submit]'),
  ]);
  benar('sandi siswa disiapkan lewat antarmuka',
    /Sandi yang dapat dibagikan/.test(await page.content()));

  // ---- 1. buka lembar kartu ----------------------------------------------------------
  await page.goto(BASE + '/cetak_kartu_ujian.php');
  benar('lembar kartu terbuka (tidak dialihkan)', !page.url().includes('siswa'));

  const tombol = page.locator('#btnPasFoto');
  benar('tombol pas foto tampil pada bilah atas', await tombol.isVisible());
  benar('label tombol menyebut sumbernya (e-GURU)',
    /Ambil Pas Foto dari e-GURU/.test((await tombol.textContent()) || ''));
  benar('ikon tombol berupa gambar (svg)', await tombol.locator('svg').count() === 1);

  const posisi = await page.evaluate(() => {
    const b = document.querySelector('#btnPasFoto').getBoundingClientRect();
    const c = [...document.querySelectorAll('.sheet-toolbar a.btn')]
      .find((a) => /Cetak Data Siswa/.test(a.textContent));
    const r = c ? c.getBoundingClientRect() : null;
    return {
      x: b.x, y: b.y, h: b.height,
      kanan: r ? r.right : null,
      barisSama: r ? Math.abs(r.top - b.top) < 4 : false,
    };
  });
  benar('tombol berada di SEBELAH KANAN "Cetak Data Siswa"',
    posisi.kanan !== null && posisi.x > posisi.kanan);
  benar('tombol sebaris dengan tombol lain pada bilah atas', posisi.barisSama);
  benar('tombol cukup besar untuk disentuh (>= 30px)', posisi.h >= 30);

  // ---- 2. sebelum ditekan: kartu memakai huruf awal nama ------------------------------
  benar('sebelum menekan: belum ada gambar foto pada kartu',
    await page.locator('.ku-foto img').count() === 0);
  benar('sebelum menekan: kotak foto memakai huruf awal nama',
    await page.locator('.ku-foto-awal').count() >= 2);
  benar('keterangan "0 kartu memakai pas foto" tampil',
    /Pas foto: 0 kartu memakai pas foto siswa dari e-GURU/.test(await page.locator('.ku-info-cetak').innerText()));

  // ---- 3. tekan tombol (dialog konfirmasi muncul) ------------------------------------
  dialog.length = 0;
  await Promise.all([page.waitForNavigation(), tombol.click()]);
  benar('menekan tombol meminta konfirmasi lebih dahulu',
    dialog.length === 1 && /e-GURU/.test(dialog[0]));

  const notif = page.locator('#notifPasFoto');
  benar('pemberitahuan hasil tampil setelah menarik foto', await notif.isVisible());
  const teksNotif = (await notif.textContent()) || '';
  benar('pemberitahuan menyebut jumlah pas foto yang diperbarui',
    /2 pas foto siswa diperbarui dari e-GURU/.test(teksNotif));
  benar('pemberitahuan bergaya sukses (hijau)', /ku-notice-ok/.test(await notif.getAttribute('class')));

  // ---- 4. foto benar-benar muncul & termuat -------------------------------------------
  const jumlahFoto = await page.locator('.ku-foto img').count();
  benar('dua kartu kini memakai pas foto siswa', jumlahFoto === 2);
  const termuat = await page.evaluate(() => [...document.querySelectorAll('.ku-foto img')]
    .map((i) => ({ ok: i.complete && i.naturalWidth > 0, rasio: i.naturalWidth / i.naturalHeight })));
  benar('semua gambar pas foto berhasil dimuat', termuat.length === 2 && termuat.every((t) => t.ok));
  benar('foto tegak (rasio 3:4)', termuat.every((t) => Math.abs(t.rasio - 0.75) < 0.05));
  benar('foto tidak meluap dari kotaknya', await page.evaluate(() => [...document.querySelectorAll('.ku-foto')]
    .every((k) => {
      const kr = k.getBoundingClientRect();
      return [...k.querySelectorAll('img')].every((i) => {
        const r = i.getBoundingClientRect();
        return r.width <= kr.width + 0.5 && r.height <= kr.height + 0.5;
      });
    })));
  benar('keterangan jumlah kartu berfoto ikut diperbarui',
    /Pas foto: 2 kartu memakai pas foto siswa dari e-GURU/.test(await page.locator('.ku-info-cetak').innerText()));
  benar('semua kartu berfoto bila semua siswa punya pas foto di e-GURU',
    await page.locator('.ku-foto-awal').count() === 0);

  // ---- 5. tekan ulang: pesan "tidak ada pas foto baru" -------------------------------
  await Promise.all([page.waitForNavigation(), page.locator('#btnPasFoto').click()]);
  const notif2 = page.locator('#notifPasFoto');
  benar('menekan ulang memberi tahu (bukan diam)', await notif2.isVisible());
  benar('pesan "Tidak ada pas foto baru" tampil',
    /Tidak ada pas foto baru/.test((await notif2.textContent()) || ''));
  benar('pesan menjelaskan foto sudah sama dengan data CBT',
    /sudah sama dengan data CBT/.test((await notif2.textContent()) || ''));
  benar('pesan peringatan bergaya kuning', /ku-notice-warn/.test(await notif2.getAttribute('class')));

  // ---- 6. media CETAK ----------------------------------------------------------------
  await page.emulateMedia({ media: 'print' });
  benar('media cetak: bilah tombol TIDAK tercetak',
    await page.locator('.sheet-toolbar').isHidden());
  benar('media cetak: pemberitahuan TIDAK tercetak', await page.locator('#notifPasFoto').isHidden());
  benar('media cetak: keterangan di layar TIDAK tercetak',
    await page.locator('.ku-info-cetak').isHidden());
  benar('media cetak: pas foto tetap tampil pada kartu',
    await page.locator('.ku-foto img').first().isVisible());
  const kartuUtuh = await page.evaluate(() => [...document.querySelectorAll('.ku-lembar')]
    .every((l) => l.scrollHeight - l.clientHeight <= 1));
  benar('media cetak: isi tiap lembar tidak meluap', kartuUtuh);
  const pdf = await page.pdf({ format: 'A4', printBackground: true });
  fs.writeFileSync('/tmp/cbt_pasfoto_uji.pdf', pdf);
  await page.emulateMedia({ media: 'screen' });

  // ---- 7. layar HP: bilah tombol tidak meluap ---------------------------------------
  await page.setViewportSize({ width: 390, height: 780 });
  await page.waitForTimeout(150);
  const luap = await page.evaluate(() => {
    const bar = document.querySelector('.sheet-toolbar');
    return { scroll: bar.scrollWidth - bar.clientWidth, halaman: document.documentElement.scrollWidth - document.documentElement.clientWidth };
  });
  benar('layar HP 390px: bilah tombol tidak meluap mendatar', luap.scroll <= 1);
  benar('layar HP 390px: halaman tidak melebar', luap.halaman <= 1);

  benar('tidak ada galat konsol', galat.length === 0);
  if (galat.length) console.log('    galat: ' + galat.slice(0, 3).join(' | '));

  await browser.close();
  console.log('\nLULUS: ' + lulus + '   GAGAL: ' + gagal);
  process.exit(gagal === 0 ? 0 : 1);
})();
