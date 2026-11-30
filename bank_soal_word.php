<?php
/**
 * UNDUH BANK SOAL dalam bentuk WORD (.docx) — naskah rapi + kunci jawaban + gambar soal.
 * Berkas dibuat di sisi server memakai modul `inc/docx.php` (tanpa pustaka luar).
 *
 * Bentuk naskah mengikuti contoh dokumen yang diunggah pemilik (v1.30.0):
 *   NASKAH ASESMEN                      ← judul, rata tengah, tebal
 *   <Mata Pelajaran>                    ← rata tengah
 *   <keterangan lembaga/semester>       ← kecil (10 pt)
 *   [baris kecil: jenis soal | skor | mapel | guru]   ← satu baris kecil di ATAS soal
 *   1. <pertanyaan>                     ← NOMOR OTOMATIS Word (w:numPr; ikut menyesuaikan bila
 *                                          guru menyisipkan/menghapus soal di Word)
 *      A. <opsi> … (menjorok)
 *      Kunci Jawaban: …
 *      Pembahasan: …
 *
 * Seluruh teks memakai **Times New Roman 12 pt** (baris keterangan kecil 10 pt) — permintaan
 * pemilik: *"buat hasil unduh word dan dokumen cetak seperti contoh (Jenis huruf times new roman,
 * ukuran 12) termasuk format numbering yang rapi"*.
 *
 * Keputusan pemilik atas pertanyaan perencanaan (JANGAN diubah tanpa bertanya):
 *   1. nomor soal → penomoran OTOMATIS Word (bukan angka tertulis);
 *   2. keterangan kecil tiap soal (jenis/skor/mapel/guru) → TETAP ditampilkan satu baris di atas soal;
 *   3. tabel RINGKASAN KUNCI JAWABAN di akhir dokumen → TETAP ada.
 */
declare(strict_types=1);
require_once __DIR__ . '/inc/init.php';
require_once __DIR__ . '/inc/docx.php';
require_once __DIR__ . '/inc/bank_soal.php';

$u = require_sekolah();
if (!is_guru() && !is_operator() && !is_super()) {
    tolak403('Halaman ini untuk akun Guru atau pengelola sekolah.');
}

// Huruf & ukuran naskah: Times New Roman 12 pt, keterangan kecil 10 pt.
docx_font_set('Times New Roman', 12, 10);

$f = bank_saring();
$soal = bank_soal_list($f);
$guruNama = trim((string) (guru_saya()['nama'] ?? ($u['nama'] ?? '')));
$sekolah = (string) setting('nama');
$label = bank_label_saring($f);

// Baris mata pelajaran di bawah judul: saringan mapel → mapel tunggal pada data → "Semua Mata
// Pelajaran" (sama seperti contoh: judul naskah lalu nama mata pelajaran).
$mapelJudul = '';
if ((int) ($f['mapel'] ?? 0) > 0) {
    $mapelJudul = mapel_nama((int) $f['mapel']);
} else {
    $unik = [];
    foreach ($soal as $s) {
        $n = trim((string) ($s['mapel'] ?? ''));
        if ($n !== '' && !in_array($n, $unik, true)) {
            $unik[] = $n;
        }
    }
    if (count($unik) === 1) {
        $mapelJudul = $unik[0];
    }
}
if ($mapelJudul === '' || $mapelJudul === '-') {
    $mapelJudul = 'Semua Mata Pelajaran';
}

$blok = [];
$blok[] = ['teks' => 'NASKAH ASESMEN', 'tebal' => true, 'tengah' => true, 'jarak' => 40];
$blok[] = ['teks' => $mapelJudul, 'tengah' => true, 'jarak' => 40];
$barisLembaga = [];
if ($sekolah !== '') {
    $barisLembaga[] = $sekolah;
}
$barisLembaga[] = 'Semester ' . setting('semester', '-') . ' Tahun Ajaran ' . setting('tahun_ajaran', '-');
$blok[] = ['teks' => implode(' | ', $barisLembaga), 'tengah' => true, 'kecil' => true, 'jarak' => 40];

$info = ['Jumlah soal: ' . count($soal), 'Dicetak ' . tanggal_id(date('Y-m-d'))];
if ($guruNama !== '') {
    $info[] = 'Penyusun: ' . $guruNama;
}
$blok[] = ['teks' => implode(' | ', $info), 'tengah' => true, 'kecil' => true, 'jarak' => $label ? 40 : 200];

// Saringan lain (ujian, jenis soal, guru, gambar, kata kunci). "Mata Pelajaran: …" tidak diulang
// karena sudah menjadi baris judul di atas.
$labelSisa = array_values(array_filter($label, static function (string $x): bool {
    return str_starts_with($x, 'Mata Pelajaran:') === false;
}));
if ($labelSisa) {
    $blok[] = ['teks' => 'Saringan: ' . implode(' | ', $labelSisa), 'tengah' => true, 'kecil' => true, 'jarak' => 200];
}

if (!$soal) {
    $blok[] = ['teks' => 'Tidak ada soal pada saringan yang dipilih.', 'miring' => true];
}

$ringkasKunci = [];
foreach ($soal as $i => $s) {
    $nomor = $i + 1;

    // Baris kecil DI ATAS soal (keputusan pemilik): jenis soal | skor | mapel | guru.
    $ket = [jenis_soal_label($s['jenis']), 'skor ' . r1($s['skor'])];
    if (trim((string) ($s['mapel'] ?: '')) !== '') {
        $ket[] = (string) $s['mapel'];
    }
    if (trim((string) ($s['guru'] ?: '')) !== '') {
        $ket[] = (string) $s['guru'];
    }
    $blok[] = ['teks' => implode(' | ', $ket), 'kecil' => true, 'miring' => true, 'jarak' => 20, 'jaga' => true];

    // Soal bernomor otomatis (Word yang memberi nomor 1., 2., … dengan indent menggantung).
    $blok[] = ['teks' => (string) $s['pertanyaan'], 'nomor' => true, 'indent' => 425, 'gantung' => 425,
        'jarak' => 60, 'jaga' => true];

    // Gambar soal (disisipkan bila berkasnya dapat diambil)
    $gambar = soal_gambar($s);
    if ($gambar !== '') {
        $bytes = unduh_url($gambar);
        // Ambang kecil saja: cukup memastikan berkasnya benar-benar berisi data gambar
        // (jangan menolak gambar mungil — pernah terjadi karena ambang 100 byte).
        if ($bytes !== null && strlen($bytes) > 8) {
            [$ext] = gambar_jenis($bytes);
            $blok[] = ['gambar' => [$bytes, $ext, 10.5]];
        } else {
            $blok[] = ['teks' => '(gambar soal tersedia pada aplikasi: ' . $gambar . ')', 'miring' => true,
                'kecil' => true, 'indent' => 425];
        }
    }

    // Pilihan jawaban (menjorok 0,5 inci di bawah teks soal)
    if ($s['opsi_arr']) {
        $jmlOpsi = count($s['opsi_arr']);
        foreach ($s['opsi_arr'] as $oi => $teks) {
            $huruf = huruf_opsi($oi);
            $tanda = '';
            if ($s['jenis'] === 'pg') {
                $tanda = ((int) $s['kunci'] === $oi) ? '  <-- kunci' : '';
            } elseif ($s['jenis'] === 'pgk') {
                $tanda = (is_array($s['kunci']) && in_array($oi, array_map('intval', $s['kunci']), true)) ? '  <-- kunci' : '';
            }
            $terakhir = ($oi === $jmlOpsi - 1);
            if ($s['jenis'] === 'bs') {
                $blok[] = ['teks' => $huruf . '. ' . (string) $teks . '   ( ' . ((is_array($s['kunci']) && atas((string) ($s['kunci'][$oi] ?? '')) === 'B') ? 'B' : 'S') . ' )',
                    'indent' => 720, 'jarak' => 20, 'jaga' => !$terakhir];
                continue;
            }
            if ($s['jenis'] === 'jodoh') {
                $blok[] = ['teks' => $huruf . '. ' . (string) $teks, 'indent' => 720, 'jarak' => 20,
                    'jaga' => !$terakhir];
                continue;
            }
            $blok[] = ['teks' => $huruf . '. ' . (string) $teks . $tanda, 'indent' => 720, 'jarak' => 20,
                'jaga' => !$terakhir];
        }
        if ($s['jenis'] === 'jodoh') {
            $bagian = [];
            foreach ($s['opsi_arr'] as $oi => $teks) {
                $bagian[] = huruf_opsi($oi) . ' -> ' . (string) (is_array($s['kunci']) ? ($s['kunci'][$oi] ?? '-') : '-');
            }
            $blok[] = ['teks' => 'Pasangan: ' . implode('  ', $bagian), 'indent' => 720, 'kecil' => true, 'jarak' => 40];
        }
    }

    $blok[] = ['teks' => 'Kunci Jawaban: ' . bank_kunci_teks($s), 'tebal' => true, 'indent' => 425, 'jarak' => 40];
    if (trim((string) $s['pembahasan']) !== '') {
        $blok[] = ['teks' => 'Pembahasan: ' . (string) $s['pembahasan'], 'indent' => 425, 'jarak' => 160];
    } else {
        $blok[] = ['teks' => '', 'jarak' => 120];
    }
    $ringkasKunci[] = [$nomor, bank_kunci_teks($s)];
}

// Tabel ringkasan kunci jawaban di akhir dokumen (keputusan pemilik: TETAP ada).
if ($ringkasKunci) {
    $blok[] = ['teks' => 'RINGKASAN KUNCI JAWABAN', 'tebal' => true, 'tengah' => true, 'jarak' => 120];
    $barisTabel = [];
    foreach ($ringkasKunci as $rk) {
        $barisTabel[] = [(string) $rk[0], (string) $rk[1]];
    }
    $blok[] = ['tabel' => [['No', 'Kunci Jawaban'], $barisTabel]];
}

$docx = docx_bangun($blok);
$slug = strtolower(trim(preg_replace('/[^A-Za-z0-9]+/', '-', $sekolah) ?? '', '-'));
docx_kirim('bank-soal' . ($slug !== '' ? '-' . $slug : '') . '-' . date('Y-m-d') . '.docx', $docx);
