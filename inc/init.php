<?php
/**
 * Titik masuk setiap halaman: zona waktu, sesi, konfigurasi, helper, dan basis data.
 *
 * Modul HALAMAN DEPAN (`inc/landing.php`) sudah DIHAPUS pada v1.14.0 — permintaan pemilik:
 * landing page & pendaftaran sekolah tidak dipakai lagi karena data ditarik dari e-GURU.
 */
declare(strict_types=1);
// ===================== JALUR AWALAN GANDA (DOMAIN SENDIRI) =====================
// Pola yang sama dengan e-GURU v1.71.3: bila alamat yang dibuka memuat awalan slug DUA KALI
// (mis. `https://domain-sendiri/cbt/cbt/`), pengunjung dialihkan satu tingkat ke atas memakai
// alamat RELATIF ('../…') sehingga benar di KEDUA alamat:
//   domain-sendiri/cbt/                      -> domain-sendiri/
//   supanto.vibecoder.co.id/cbt/cbt/         -> supanto.vibecoder.co.id/cbt/
// Hanya GET/HEAD yang dialihkan (POST tidak boleh kehilangan isian). Slug = nama folder aplikasi.
if (PHP_SAPI !== 'cli' && isset($_SERVER['REQUEST_URI'])) {
    $__slug   = basename(dirname(__DIR__));
    $__jalur  = (string) (parse_url((string) $_SERVER['REQUEST_URI'], PHP_URL_PATH) ?: '/');
    $__metode = strtoupper((string) ($_SERVER['REQUEST_METHOD'] ?? 'GET'));
    $__pola   = '#^/' . preg_quote($__slug, '#') . '/' . preg_quote($__slug, '#') . '(?=/|$)#i';
    if (($__metode === 'GET' || $__metode === 'HEAD') && preg_match($__pola, $__jalur)) {
        $__sisa   = (string) preg_replace($__pola, '', $__jalur);
        $__tujuan = '../' . ltrim($__sisa, '/');
        $__q      = (string) ($_SERVER['QUERY_STRING'] ?? '');
        if ($__q !== '') {
            $__tujuan .= '?' . $__q;
        }
        header('Location: ' . $__tujuan, true, 302);
        exit;
    }
    unset($__slug, $__jalur, $__metode, $__pola, $__sisa, $__tujuan, $__q);
}

date_default_timezone_set('Asia/Jakarta');

require_once __DIR__ . '/config.php';

if (!is_dir(SESI_DIR)) {
    @mkdir(SESI_DIR, 0775, true);
}
if (is_dir(SESI_DIR) && is_writable(SESI_DIR)) {
    session_save_path(SESI_DIR);
}
if (session_status() !== PHP_SESSION_ACTIVE) {
    @session_start();
}

// Kesalahan PHP dicatat ke log server dan TIDAK dicetak ke halaman: keluaran tak sengaja di
// tengah permintaan dapat membuat header('Location: …') gagal ("headers already sent"),
// sehingga tombol simpan terlihat tidak bekerja tanpa pesan yang jelas.
ini_set('display_errors', '0');
ini_set('log_errors', '1');
error_reporting(E_ALL);

require_once __DIR__ . '/helpers.php';

// ===================== ALAMAT RAPI: PENYARING KELUARAN (v1.37.0) =====================
// Seluruh keluaran halaman ditampung lalu tautan internalnya dirapikan (`ujian.php` → `ujian`)
// sehingga `.php` tidak lagi terlihat pada alamat yang dibuka pengguna. Dipasang DI SINI (satu
// titik, dimuat setiap halaman) supaya tidak ada halaman yang terlewat — termasuk halaman masuk,
// dasbor, formulir, dan lembar cetak. Keluaran biner (`.docx`, CSV, JSON) dilewati oleh filter
// (lihat `rapikan_keluaran_tautan()` di inc/helpers.php).
ob_start('rapikan_keluaran_tautan');

require_once __DIR__ . '/db.php';
// v1.25.0: Log Aktivitas (Super Admin) — helper pencatatan masuk/keluar/gagal & sesi online.
require_once __DIR__ . '/log.php';
require_once __DIR__ . '/layout.php';
