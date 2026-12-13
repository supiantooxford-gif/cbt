<?php
/**
 * TAMPILAN JAWABAN SISWA PER BUTIR SOAL (v1.35.0).
 *
 * Permintaan pemilik: *"Tambahkan fitur lihat jawaban siswa. Tujuannya untuk mengetahui jawaban
 * per siswanya."* Dipakai halaman `jawaban_siswa.php` (tombol **Lihat Jawaban** pada kolom Aksi
 * tabel Daftar Nilai) dan halaman Koreksi.
 *
 * SATU SUMBER aturan tampilan: jangan menyusun ulang teks jawaban di halaman. Modul ini mengubah
 * jawaban mentah (`jawaban.jawaban`, JSON) menjadi teks yang dapat dibaca menurut JENIS soal:
 *  - pg     : "B. <teks opsi>" — huruf mengikuti urutan yang DILIHAT siswa (`opsi_urut()`).
 *  - pgk    : daftar opsi terpilih (satu per baris).
 *  - bs     : tiap pernyataan + pilihan siswa (Benar/Salah) + kuncinya.
 *  - jodoh  : tiap pernyataan kiri → pasangan yang dipilih siswa + pasangan yang benar.
 *  - isian / uraian : teks jawaban apa adanya.
 * Penilaian memakai `soal_nilai()` yang sama dengan mesin ujian, dan skor guru (`jawaban.manual = 1`)
 * tetap menang — jadi angka pada halaman ini SELALU sama dengan Nilai pada Daftar Nilai.
 */
declare(strict_types=1);

/** Label + kelas pil untuk satu keadaan butir. */
function jawaban_status_pil(string $status): array
{
    return match ($status) {
        'benar'   => ['Benar', 'pil-ok'],
        'sebagian' => ['Sebagian benar', 'pil-warn'],
        'salah'   => ['Salah', 'pil-err'],
        'kosong'  => ['Kosong', 'pil-mut'],
        'manual'  => ['Dinilai guru', 'pil-info'],
        'koreksi' => ['Otomatis (kata kunci)', 'pil-info'],
        default   => ['-', 'pil-mut'],
    };
}

/** Teks opsi pilihan ganda beserta hurufnya PADA URUTAN YANG DILIHAT SISWA. */
function jawaban_opsi_berhuruf(array $soal, int $asli, array $ujian, int $sesiId): string
{
    $opsi = $soal['opsi_arr'] ?? [];
    if (!isset($opsi[$asli])) {
        return '';
    }
    $n = count($opsi);
    $urut = opsi_urut((int) ($soal['id'] ?? 0), $ujian, $sesiId, $n);
    $pos = array_search($asli, $urut, true);
    $huruf = huruf_opsi($pos === false ? 0 : (int) $pos);
    return $huruf . '. ' . (string) $opsi[$asli];
}

/**
 * Ringkasan satu butir untuk seorang siswa.
 *
 * @param array      $soal    soal lengkap (`soal_lengkap()`)
 * @param array|null $row     baris `jawaban` milik sesi ini (null = tidak menjawab)
 * @param array      $ujian   baris ujian (untuk pengacakan opsi)
 * @param int        $sesiId  sesi ujian (seed pengacakan + penilaian)
 * @return array{jawab:string[], kunci:string[], status:string, pil:string, label:string,
 *               skor:float, maks:float, manual:bool, mentah:mixed}
 */
function jawaban_siswa_butir(array $soal, ?array $row, array $ujian, int $sesiId): array
{
    $jenis = (string) ($soal['jenis'] ?? 'pg');
    $maks = (float) ($soal['skor'] ?? 0);
    $opsi = $soal['opsi_arr'] ?? [];
    $kunciArr = $soal['kunci'] ?? [];
    $mentah = $row ? jawaban_nilai_mentah($row['jawaban'] ?? null) : null;
    $manual = $row !== null && (int) ($row['manual'] ?? 0) === 1;

    $jawab = [];
    $kunci = [];
    $status = 'kosong';
    $skor = 0.0;

    if ($mentah === null) {
        $jawab[] = '(tidak dijawab)';
    } elseif (in_array($jenis, ['pg', 'pgk'], true)) {
        $pilih = $jenis === 'pg' ? [(int) $mentah] : array_map('intval', is_array($mentah) ? $mentah : []);
        $pilih = array_values(array_unique(array_filter($pilih, fn($x) => $x >= 0)));
        foreach ($pilih as $asli) {
            $t = jawaban_opsi_berhuruf($soal, (int) $asli, $ujian, $sesiId);
            if ($t !== '') {
                $jawab[] = $t;
            }
        }
        foreach ((is_array($kunciArr) ? $kunciArr : [$kunciArr]) as $k) {
            $kt = jawaban_opsi_berhuruf($soal, (int) $k, $ujian, $sesiId);
            if ($kt !== '') {
                $kunci[] = $kt;
            }
        }
        if (!$jawab) {
            $jawab[] = '(tidak dijawab)';
        }
    } elseif ($jenis === 'bs') {
        $label = fn(string $v) => $v === 'B' ? 'Benar' : ($v === 'S' ? 'Salah' : '-');
        $kunciRingkas = [];
        foreach ($opsi as $oi => $teks) {
            $pilih = is_array($mentah) ? strtoupper((string) ($mentah[$oi] ?? '')) : '';
            $benarKunci = strtoupper((string) (is_array($kunciArr) ? ($kunciArr[$oi] ?? '') : ''));
            $jawab[] = ($oi + 1) . '. ' . (string) $teks . ' → ' . $label($pilih)
                . ($pilih !== '' && $benarKunci !== '' && $pilih !== $benarKunci ? ' (seharusnya ' . $label($benarKunci) . ')' : '');
            if ($benarKunci !== '') {
                $kunciRingkas[] = ($oi + 1) . '. ' . $label($benarKunci);
            }
        }
        if ($kunciRingkas) {
            $kunci[] = implode(' · ', $kunciRingkas);
        }
    } elseif ($jenis === 'jodoh') {
        $n = count($opsi);
        $urut = jodoh_urut((int) ($soal['id'] ?? 0), $sesiId, $n);
        $kunciArr = is_array($kunciArr) ? $kunciArr : [];
        foreach ($opsi as $oi => $teks) {
            $pos = is_array($mentah) ? (string) ($mentah[$oi] ?? '') : '';
            $dipilih = '-';
            if ($pos !== '' && is_numeric($pos) && isset($urut[(int) $pos])) {
                $dipilih = (string) ($kunciArr[(int) $urut[(int) $pos]] ?? '-');
            }
            $jawab[] = huruf_opsi((int) $oi) . '. ' . (string) $teks . ' → ' . $dipilih;
            $kunci[] = huruf_opsi((int) $oi) . '. ' . (string) $teks . ' → ' . (string) ($kunciArr[$oi] ?? '-');
        }
    } else {
        $isi = is_array($mentah) ? implode(' ', array_map('strval', $mentah)) : (string) $mentah;
        $jawab[] = trim($isi) !== '' ? trim($isi) : '(tidak dijawab)';
        // Kunci isian/uraian berisi kemungkinan jawaban (kata kunci); ditulis satu baris agar ringkas.
        $kunciArr = array_values(array_filter(
            array_map(fn($k) => trim((string) $k), is_array($kunciArr) ? $kunciArr : [$kunciArr]),
            fn($k) => $k !== ''
        ));
        if ($kunciArr) {
            $kunci[] = implode($jenis === 'isian' ? ' / ' : ' | ', $kunciArr);
        }
    }

    if ($mentah !== null) {
        if ($manual) {
            $status = 'manual';
        } else {
            $hit = soal_nilai($soal, $mentah, $sesiId);
            $status = (string) ($hit['status'] ?? 'salah');
        }
    }
    if ($manual) {
        $skor = (float) ($row['skor'] ?? 0);
    } elseif ($mentah !== null) {
        $skor = (float) soal_nilai($soal, $mentah, $sesiId)['skor'];
    }
    [$label, $pil] = jawaban_status_pil($status);

    return [
        'jawab' => $jawab, 'kunci' => $kunci, 'status' => $status, 'pil' => $pil, 'label' => $label,
        'skor' => $skor, 'maks' => $maks, 'manual' => $manual, 'mentah' => $mentah,
    ];
}
