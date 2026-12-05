# TemanNebula

**Nebula Pterodactyl theme + Burgundy preset + one-command installer.**

![Login preview](assets/preview-login.png)

Repo ini berisi:

- `nebulaptero.zip` — paket tema Nebula Blueprint.
- `install.sh` — installer otomatis (deteksi dependency, Blueprint, Node, Yarn, swap, backup, rollback).
- `assets/burgundy.css` — lapisan warna burgundy + perbaikan kontras teks dan pagination mobile.
- `assets/nebula-burgundy-bg.webp` — background anime burgundy.
- `patches/DashboardContainer.tsx` — patch kotak **Search server** di halaman dashboard (di atas daftar server).
- `scripts/apply-preset.php` — preset warna burgundy (login, dashboard, sidebar, card, input, tombol).

## Instalasi 1 perintah

Jalankan sebagai **root** di VPS yang **sudah ada Pterodactyl Panel**:

```bash
bash <(curl -fsSL "https://raw.githubusercontent.com/victor3232/temanebula/v1.0.3/install.sh")
```

Installer akan otomatis:

1. Cek OS, panel Pterodactyl, PHP, database.
2. Install paket yang belum ada (`curl`, `git`, `unzip`, `zip`, `jq`, MariaDB client).
3. Install **Node.js 22** jika belum ada / masih < 22.
4. Install **Yarn** jika belum ada.
5. Menambah swap sementara jika RAM kecil, supaya build asset tidak OOM.
6. Backup panel + database ke `/root/temanebula-backup-<tanggal>/` + membuat `restore.sh`.
7. Install **Blueprint Framework** jika belum ada.
8. Install **Nebula 1.8-3** jika belum ada.
9. Patch kotak **Search server** di dashboard + rebuild asset panel.
10. Terapkan preset **Burgundy** ke Nebula (login, dashboard, sidebar, card, input, tombol).
11. Copy background anime ke panel dan set sebagai background login + dashboard.
12. Clear cache dan restart panel.

Kalau Blueprint/Nebula sudah terpasang, installer **tidak menghapus** tema; dia hanya menerapkan preset warna.

## Blueprint pinned — tidak auto-update

Installer **tidak** memakai `releases/latest` dari upstream Blueprint. Blueprint diambil dari release yang sudah dipin:

```text
Repo  : victor3232/framework (fork kamu)
Tag   : beta-2026-08
Asset : release.zip
URL   : https://github.com/victor3232/framework/releases/download/beta-2026-08/release.zip
```

Jadi walaupun repo upstream Blueprint update, panel kamu **tidak ikut berubah otomatis**.

Kalau nanti kamu memang mau update Blueprint:

1. Buat release baru di fork `victor3232/framework` (misalnya tag `beta-2027-01`) + upload `release.zip`.
2. Ganti `BLUEPRINT_RELEASE_TAG` di `install.sh`.
3. Tag repo `temanebula` versi baru.

Kalau release di fork belum ada, installer akan fallback ke upstream dengan **tag yang sama** (`beta-2026-08`) — tetap pinned, bukan latest.

## Syarat

- VPS **Debian/Ubuntu** (tested Debian 12).
- **Pterodactyl Panel sudah terinstall** di `/var/www/pterodactyl`.
- Akses **root**.
- Koneksi internet.
- Panel versi 1.15.x (tested **1.15.2**); versi lain mungkin perlu penyesuaian.

Installer ini **tidak** menginstall Pterodactyl Panel dari nol. Kalau panel belum ada, install panel dulu, lalu jalankan installer ini.

## Palet Burgundy

Warna diambil dari gambar background anime yang disertakan:

| Bagian | Warna |
|---|---|
| Background utama | `#1C010E` |
| Background sidebar | `#1A0410` |
| Card / box | `#3E0820` |
| Card hover | `#4D102A` |
| Card active | `#5C1B36` |
| Card selected | `#631C38` |
| Tombol | `#7A1E3E` |
| Tombol hover | `#A33A5E` |
| Teks utama | `#FFFFFF` |
| Teks muted / link | `#F0DEE9` |
| Border input login | `#6D3450` |
| Error / accent login | `#FF6B8A` |

Semua kombinasi teks putih di atas background burgundy sudah dicek kontrasnya **≥ 4.5:1** (WCAG AA), jadi teks tidak samar.

## Background

Installer menyalin:

```text
assets/nebula-burgundy-bg.webp -> /var/www/pterodactyl/public/nebula-burgundy-bg.webp
```

Lalu mengeset background login + dashboard ke:

```text
https://domain-panel-kamu/nebula-burgundy-bg.webp
```

Background diberi overlay burgundy gelap supaya teks putih tetap terbaca.

## Search server (dashboard)

Search ini ada di **halaman dashboard daftar server** — halaman yang sama dengan pagination yang sudah diperbaiki. **Bukan** di halaman admin.

- Ada kotak **Search** di atas daftar server.
- Ketik nama server, misalnya `ordinary`; daftar langsung difilter lewat API Pterodactyl (server name / UUID / allocation).
- Search mengikuti toggle **Showing your servers / Showing others' servers**. Kalau mau cari server orang lain, aktifkan toggle tersebut dulu.
- Hasil tetap memakai card dan pagination yang sama.
- Search di halaman **Admin → Users** tetap memakai search bawaan admin (tidak diubah).

## Setelah install

1. Buka panel.
2. **Hard refresh**: `Ctrl + Shift + R` (HP: tutup tab / clear cache).
3. Cek halaman login, dashboard, sidebar, card server, input, tombol.
4. Kalau mau ubah warna/background, buka:

```text
Admin -> Extensions -> Nebula -> Designer
```

## Re-apply warna saja

Kalau cuma mau mengulang preset burgundy tanpa install ulang (tidak rebuild search):

```bash
bash <(curl -fsSL "https://raw.githubusercontent.com/victor3232/temanebula/v1.0.3/install.sh") --preset-only
```

## Rollback

Setiap install penuh membuat backup:

```text
/root/temanebula-backup-YYYYmmdd-HHMMSS/
├── panel.tar.gz
├── database.sql.gz
├── my.cnf
├── dbname
├── restore.sh
└── SHA256SUMS
```

Rollback:

```bash
bash /root/temanebula-backup-YYYYmmdd-HHMMSS/restore.sh
```

`restore.sh` mengembalikan file panel dan database, lalu menghapus tabel/setting ekstensi Blueprint/Nebula.

## Troubleshooting

**Build asset gagal / OOM**
Installer otomatis membuat swap 4G kalau RAM < 1.5GB. Kalau masih gagal, tambah swap manual lalu jalankan ulang.

**Pagination server list tidak kelihatan di HP**
`burgundy.css` sudah memindahkan pagination ke atas mobile nav (`bottom: 95px`, `z-index: 100`). Hard refresh.

**Login/dashboard masih terlihat default**
Pastikan Blueprint + Nebula terinstall:

```bash
cd /var/www/pterodactyl
blueprint -query nebula
php artisan view:clear
```

**Halaman admin tidak berubah**
Nebula adalah tema **client** (login + dashboard user). Halaman admin Pterodactyl tetap memakai tampilan AdminLTE bawaan. Installer ini tidak mengubah halaman admin.

**Warna tidak berubah setelah edit Designer**
Hard refresh. Setting disimpan di tabel `settings` dengan prefix `nebula::`.

## Struktur repo

```text
temanebula/
├── install.sh
├── nebulaptero.zip
├── assets/
│   ├── burgundy.css
│   └── nebula-burgundy-bg.webp
├── scripts/
│   └── apply-preset.php
└── README.md
```

## Catatan lisensi

Nebula adalah tema berbayar. Gunakan repo/paket ini hanya jika kamu punya lisensi Nebula yang sah. Repo ini tidak menjual ulang tema; ini paket instalasi untuk deployment milik sendiri.

## Keamanan

- Tidak ada token GitHub / password / kredensial yang disimpan di repo.
- Installer berjalan sebagai root dan mengubah panel; selalu baca script sebelum menjalankan.
- Backup otomatis dibuat sebelum perubahan.
