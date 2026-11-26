<?php
/** Keluar dari aplikasi. */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';

// v1.25.0: catat aktivitas "keluar" + hilangkan sesi dari daftar pengguna online
// (Log Aktivitas Super Admin). Dipanggil SEBELUM sesi dihancurkan.
log_sesi_selesai(current_user());

$_SESSION = [];
if (ini_get('session.use_cookies')) {
    $p = session_get_cookie_params();
    setcookie(session_name(), '', time() - 42000, $p['path'], $p['domain'], (bool) $p['secure'], (bool) $p['httponly']);
}
session_destroy();
redirect('login.php');
