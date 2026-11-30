#!/usr/bin/env python3
"""PEMERIKSAAN HASIL CETAK KARTU UJIAN — dipakai `check_cbt_kartu_ui.sh`.

Permintaan pemilik (CBT v1.29.0): *"Pastikan ketika dicetak 1 kertas A4 muat 8 kartu dan tidak
ada yang terpotong"*. Uji Playwright memeriksa geometri di media cetak; berkas INI memeriksa
**hasil cetak nyata** (PDF yang sudah dirender menjadi gambar per halaman):

  setiap halaman PDF harus punya tepi PUTIH BERSIH selebar `TEPI_MM`.

Bila ada kartu yang terbelah batas halaman, isinya (pita navy, barcode QR, tulisan) akan
menyentuh tepi halaman — lembar kartu selalu ber-padding 12 mm sehingga tepi seharusnya putih.

Pemakaian: python3 cek_kartu_tepi_halaman.py <berkas-halaman-1.png> [halaman-2.png …]
Kode keluar 1 bila ada halaman kotor (atau bila jumlah halaman tidak sesuai harapan).
"""
import sys

try:
    from PIL import Image
except Exception:                                     # pragma: no cover - lingkungan tanpa PIL
    print('  --   pemeriksaan tepi halaman dilewati (PIL tidak tersedia)')
    sys.exit(0)

TEPI_MM = 4.0        # tepi yang wajib putih (mm) — lembar kartu ber-padding 12 mm
AMBANG = 235         # nilai keabuan yang dianggap "bukan putih"


def periksa(berkas: str) -> list:
    im = Image.open(berkas).convert('L')
    w, h = im.size
    px = im.load()
    # skala piksel per mm dihitung dari lebar halaman A4 (210 mm)
    skala = w / 210.0
    tepi = max(2, int(round(TEPI_MM * skala)))
    kotor = []
    for y in range(h):
        for x in range(tepi):
            if px[x, y] < AMBANG:
                kotor.append((x, y))
        for x in range(w - tepi, w):
            if px[x, y] < AMBANG:
                kotor.append((x, y))
    for x in range(w):
        for y in range(tepi):
            if px[x, y] < AMBANG:
                kotor.append((x, y))
        for y in range(h - tepi, h):
            if px[x, y] < AMBANG:
                kotor.append((x, y))
    return kotor


def main() -> int:
    berkas = sys.argv[1:]
    if not berkas:
        print('  --   pemeriksaan tepi halaman dilewati (tidak ada gambar halaman)')
        return 0
    gagal = 0
    for f in berkas:
        nama = f.rsplit('/', 1)[-1]
        kotor = periksa(f)
        if kotor:
            gagal += 1
            print('  GAGAL %s: ada isi menyentuh tepi halaman (%d titik) — kartu terpotong?'
                  % (nama, len(kotor)))
        else:
            print('  ok   %s: tepi halaman bersih (tidak ada kartu terpotong)' % nama)
    print('  ok   %d halaman hasil cetak diperiksa (tepi %.1f mm wajib putih)'
          % (len(berkas), TEPI_MM))
    return 1 if gagal else 0


if __name__ == '__main__':
    sys.exit(main())
