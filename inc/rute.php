<?php
/**
 * ALAMAT RAPI (v1.37.0) — SATU-SATUNYA tempat alamat TANPA akhiran `.php` diterjemahkan menjadi
 * berkas halaman yang sebenarnya.
 *
 * Permintaan pemilik: *"Apakah bisa semua alamat .php di sembunyikan agar terlihat profesional?
 * seperti aplikasi supervisi atau e-guru yang tidak muncul"* — jadi seluruh tautan yang dibuat
 * aplikasi berbunyi rapi (`…/cbt/login`, `…/cbt/ujian`) dan `.php` tidak lagi terlihat di peramban.
 *
 * CARA KERJA (penting — jangan diubah tanpa membaca; polanya SAMA dengan e-GURU v1.121.0,
 * Supervisi Guru v1.43.0, dan e-PKKM v1.21.0):
 *  • Server aplikasi ini **Caddy** dan **tidak membaca `.htaccess`** — dan memang tidak perlu apa pun:
 *    setiap jalur yang BUKAN berkas nyata sudah diserahkan ke `index.php` aplikasi (dibuktikan pada
 *    alamat live: `…/cbt/apa-saja` dijawab `index.php` aplikasi ini, bukan 404). Jadi `index.php`
 *    berperan sebagai **pintu depan (front controller)**: ia memanggil `rute_jalankan()` yang
 *    menerjemahkan jalurnya lalu memuat berkas halaman tujuan.
 *  • PHP tetap menerima jalur ASLI yang diketik pengunjung pada `REQUEST_URI`
 *    (mis. `/cbt/login`) sedangkan `SCRIPT_NAME`/`PHP_SELF` hanya memuat `/index.php`.
 *    Karena itu jalur dibaca dari `REQUEST_URI`, lalu prefiks aplikasi dibuang oleh `rute_prefiks()`
 *    HANYA bila benar-benar ada — sehingga tetap benar di SUBPATH platform (`/<slug>`) maupun bila
 *    aplikasi dilayani pada AKAR domain (prefiks = `''`).
 *  • Sebelum berkas tujuan dimuat, `$_SERVER['SCRIPT_NAME']`/`PHP_SELF`/`SCRIPT_FILENAME` DISETEL
 *    menjadi berkas tujuan (mis. `/cbt/ujian.php`). Ini WAJIB: `berkas_sekarang()` (inc/helpers.php)
 *    memakai `basename($_SERVER['SCRIPT_NAME'])` untuk penanda menu sidebar yang aktif
 *    (`menu_sidebar()` di inc/layout.php) DAN untuk gerbang aktivasi (`aktivasi_berkas_bebas()`);
 *    tanpa penyetelan itu menu tidak tersorot dan halaman aktivasi ikut terkunci.
 *  • SEMUA tautan yang dibuat aplikasi tetap **relatif** (`ujian`, `assets/style.css`) seperti
 *    sebelumnya — hanya akhiran `.php` yang dibuang oleh `tautan_rapi()` saat halaman DICETAK
 *    (lihat `rapikan_keluaran_tautan()` di inc/helpers.php). Alasannya: prefiks yang dihitung sendiri
 *    akan ditambahkan lagi oleh platform sehingga tautannya bertumpuk. Alamat rapi selalu satu
 *    tingkat (satu segmen) supaya tautan relatif tetap benar tanpa `<base>`.
 *  • Berkas `.php` yang dialamatkan langsung (`…/cbt/ujian.php`) TETAP dilayani seperti biasa (tanpa
 *    pengalihan). Tautan lama/terbookmark tetap bekerja, dan seluruh skrip uji lama yang memang
 *    memanggil alamat `.php` tidak berubah perilakunya.
 *  • Akar aplikasi (`…/cbt/`) dan `…/cbt/index` menampilkan dasbor seperti sebelumnya.
 *
 * Uji: `bash tests_cbt_rute.sh` (pada salinan aplikasi di /tmp) + `bash check_cbt_rute_ui.sh`.
 */
declare(strict_types=1);

/**
 * Prefiks publik aplikasi pada jalur yang SEDANG DIMINTA (mis. `/cbt`) atau `''` bila aplikasi
 * dilayani pada akar domain.
 *
 * Diambil dari jalur yang benar-benar diminta — bukan diasumsikan — dengan dua sumber berurutan:
 *   1. nama folder aplikasi (= slug publik; memang begitu cara platform ini bekerja), dan
 *   2. prefiks pada `SCRIPT_NAME` (sebagian server, mis. `php -S`, menaruhnya di situ).
 */
function rute_prefiks(): string
{
    static $prefiks = null;
    if ($prefiks !== null) {
        return $prefiks;
    }
    $jalur = (string) (parse_url((string) ($_SERVER['REQUEST_URI'] ?? '/'), PHP_URL_PATH) ?: '/');
    $prefiks = '';
    $folder = '/' . basename(dirname(__DIR__));
    if ($jalur === $folder || str_starts_with($jalur, $folder . '/')) {
        $prefiks = $folder;
    } else {
        $skrip = str_replace('\\', '/', (string) ($_SERVER['SCRIPT_NAME'] ?? ''));
        $pos = strrpos($skrip, '/');
        $awal = $pos === false ? '' : substr($skrip, 0, $pos);
        if ($awal !== '' && $awal !== '/' && ($jalur === $awal || str_starts_with($jalur, $awal . '/'))) {
            $prefiks = $awal;
        }
    }
    return $prefiks;
}

/** Jalur permintaan TANPA prefiks aplikasi, apa adanya (garis miring di ujung masih ada). */
function rute_jalur_mentah(): string
{
    static $mentah = null;
    if ($mentah !== null) {
        return $mentah;
    }
    $p = (string) (parse_url((string) ($_SERVER['REQUEST_URI'] ?? '/'), PHP_URL_PATH) ?: '/');
    $pre = rute_prefiks();
    if ($pre !== '' && str_starts_with($p, $pre)) {
        $p = substr($p, strlen($pre));
    }
    $mentah = $p === '' ? '/' : $p;
    return $mentah;
}

/** Jalur permintaan tanpa prefiks aplikasi & tanpa garis miring di kedua ujung (mis. `login`). */
function rute_jalur(): string
{
    return trim(rute_jalur_mentah(), '/');
}

/**
 * Teruskan permintaan ke berkas halaman tujuan bila jalurnya berupa ALAMAT RAPI.
 *
 * Mengembalikan `true` bila permintaan sudah ditangani (berkas tujuan dimuat / pengalihan dikirim)
 * sehingga pemanggil tidak boleh melanjutkan. Mengembalikan `false` untuk akar aplikasi dan jalur
 * yang tidak dikenali — pemanggil (`index.php`) lalu menjalankan dasbor seperti sebelumnya.
 *
 * Dipanggil HANYA dari `index.php` (pintu depan) dan hanya sekali per permintaan.
 */
function rute_jalankan(): bool
{
    if (PHP_SAPI === 'cli' || !isset($_SERVER['REQUEST_URI'])) {
        return false;
    }
    if (!empty($GLOBALS['__rute_aktif'])) {
        return false;   // jangan memangku permintaan yang sudah dirutekan
    }

    $metode  = strtoupper((string) ($_SERVER['REQUEST_METHOD'] ?? 'GET'));
    $jalur   = (string) (parse_url((string) $_SERVER['REQUEST_URI'], PHP_URL_PATH) ?: '/');
    $kueri   = (string) ($_SERVER['QUERY_STRING'] ?? '');
    $mentah  = rute_jalur_mentah();

    // JALUR AWALAN GANDA (`…/cbt/cbt/…`) — keadaan aplikasi yang dibuka memakai nama folder pada
    // DOMAIN SENDIRI. Alihannya ditangani `inc/init.php` (302 ke satu tingkat di atas, alamat
    // relatif) — jadi di sini permintaan diteruskan apa adanya supaya perilaku lama tidak berubah.
    $slugGanda = '/' . basename(dirname(__DIR__)) . '/' . basename(dirname(__DIR__));
    if (str_starts_with($jalur, $slugGanda . '/') || $jalur === $slugGanda) {
        return false;
    }

    // Garis miring di ujung (`…/cbt/ujian/`) dialihkan ke bentuk tanpa garis miring: tautan relatif
    // halaman akan menunjuk satu folder terlalu dalam bila alamatnya berakhir garis miring.
    // Pengalihan memakai jalur APA ADANYA seperti yang diminta pengunjung (sudah memuat prefiks yang
    // benar pada kedua keadaan: subpath platform maupun akar domain).
    if ($mentah !== '/' && str_ends_with($mentah, '/')) {
        if ($metode === 'GET' || $metode === 'HEAD') {
            $tujuan = rtrim($jalur, '/') . ($kueri !== '' ? '?' . $kueri : '');
            header('Location: ' . $tujuan, true, 301);
            exit;
        }
        $mentah = rtrim($mentah, '/');
    }

    $segmen = ltrim($mentah, '/');
    if ($segmen === '' || str_contains($segmen, '/')) {
        return false;   // akar aplikasi / jalur bertingkat → perilaku lama (dasbor)
    }
    if (preg_match('/^[A-Za-z0-9_-]+$/', $segmen) !== 1) {
        return false;   // bukan nama berkas yang sah
    }

    // `…/cbt/index` → akar aplikasi (satu alamat resmi untuk dasbor).
    if ($segmen === 'index' && ($metode === 'GET' || $metode === 'HEAD')) {
        $akar = rute_prefiks();
        header('Location: ' . ($akar === '' ? '/' : $akar . '/'), true, 301);
        exit;
    }

    $akarNyata = realpath(__DIR__ . '/..');
    $nyata     = realpath(__DIR__ . '/../' . $segmen . '.php');
    if ($akarNyata === false || $nyata === false || !is_file($nyata)) {
        return false;
    }
    // Hanya berkas DI DALAM folder aplikasi (tidak boleh keluar lewat `..`).
    if (!str_starts_with($nyata, $akarNyata . DIRECTORY_SEPARATOR)) {
        return false;
    }

    // Alamat berkas tujuan seperti yang dilihat pengunjung (memuat prefiks yang sama).
    $alamat = rute_prefiks() . '/' . $segmen . '.php';
    $_SERVER['SCRIPT_NAME']     = $alamat;
    $_SERVER['PHP_SELF']        = $alamat;
    $_SERVER['SCRIPT_FILENAME'] = $nyata;
    $GLOBALS['__rute_aktif']    = $segmen;

    require $nyata;
    return true;
}
