# Roadmap FloworkOS

Dokumen ini mencatat tahapan membangun FloworkOS: sistem operasi mandiri berbasis
kernel Linux, dengan FlowCode sebagai bahasa utama untuk userland dan komponen
FloworkOS yang kita kembangkan sendiri.

## Prinsip dan batas proyek

- **FlowCode adalah prioritas utama.** Jika pekerjaan FloworkOS terhambat karena
  fitur bahasa, compiler, runtime, atau standard library belum tersedia, lengkapi
  FlowCode dan tambahkan tesnya. Jangan mengganti implementasi inti dengan Rust
  atau bahasa lain hanya untuk menghindari kekurangan FlowCode.
- Kernel Linux upstream tetap menjadi kernel dasar. Pada tahap awal, gunakan
  driver dan fasilitas kernel Linux yang sudah ada; jangan menulis ulang kernel
  atau driver tanpa kebutuhan yang terbukti.
- **Di luar kode FlowCode, yang diizinkan hanya kernel Linux dan Slint.**
  Semua komponen dan logika FloworkOS harus ditulis dalam FlowCode.
- **Jangan gunakan X11/X.Org atau server display eksternal.** FloworkOS akan
  membangun display/window system dan compositor miliknya sendiri dalam FlowCode.
- Slint adalah toolkit GUI yang diizinkan. Integrasi final harus dikendalikan
  oleh FlowCode; jangan mempertahankan host atau adapter C++/Rust sebagai logika
  OS FloworkOS. Semua batas integrasi harus terdokumentasi dan dites.
- Kerjakan berdasarkan demo yang bisa dijalankan. Setiap tahap punya kriteria
  lulus, image yang dapat dibuat ulang, dan tes di QEMU sebelum menambah lingkup.
- Pisahkan distro Linux ini dari eksperimen kernel bare-metal FlowCode. Keduanya
  boleh berbagi bahasa dan contoh, tetapi boot, runtime, dan acceptance test-nya
  berbeda.

## Target awal

- Arsitektur: x86-64.
- Mesin uji: QEMU.
- Boot awal: kernel Linux + initramfs, langsung lewat QEMU; bootloader dan installer
  bukan prasyarat MVP.
- Hasil MVP: FloworkOS boot ke terminal serial dan berhasil menjalankan satu
  program FlowCode.
- Kernel awal: Linux 7.4.0 mainline. Source:
  [`linux-7.4.tar.xz`](./floworkos/linux-7.4.tar.xz); konfigurasi yang diuji:
  [`linux-7.4-x86_64.config`](./floworkos/configs/linux-7.4-x86_64.config).
  Pin versi dan konfigurasi kernel untuk setiap image. Sebelum menetapkan basis
  jangka panjang, bandingkan mainline dengan rilis LTS yang masih didukung.

## Status eksekusi — 24 Desember 2026

Tahap spesifikasi dan boot minimal awal sudah berjalan. Linux 7.4.0 berhasil
dikompilasi dengan GCC 15.2.0; QEMU 10.2.1 menjalankan kernel dengan BusyBox
1.37.0 di initramfs. Serial guest menampilkan versi kernel, marker boot,
`Halo FloworkOS dari FlowCode`, hasil baca fixture, serta penanganan file yang
tidak ada; shell BusyBox juga menerima perintah lewat serial. Ketiga ELF FlowCode
bersifat statis tanpa dynamic section. `strace` host mengonfirmasi jalur
`openat2` (`RESOLVE_BENEATH`), `read`, `close`, dan `write`; guest smoke test
memastikan aplikasi berjalan di kernel FloworkOS. Root filesystem ext4 256 MiB
juga berhasil boot sebagai `/dev/vda`: FlowCode membuat marker pada boot pertama
dan membaca serta memvalidasi isi yang sama pada boot kedua. `e2fsck` memulihkan
jurnal setelah smoke test dan memastikan image bersih untuk tes berikutnya.
Console interaktif FlowCode kini berjalan pada root ext4 dan telah diuji melalui
serial QEMU: perintah `help`, `version`, `kernel`, dan `exit` lolos dalam
workflow build/test. Kernel kini juga mengaktifkan DRM Bochs; QEMU
`bochs-display` berhasil membuat `bochs-drm` terinisialisasi pada boot tanpa
X.Org. Prototipe Slint C++ 1.19.1 kini juga berjalan fullscreen pada
`bochs-drm` dengan software renderer, pada 1280x800, dan memakai worker
task-counter FlowCode melalui host/NDJSON bridge yang sudah ada. UI smoke test
sekarang mengirim tiga klik pointer dan Escape melalui API event Slint serta
memverifikasi lima respons worker (`total=2`, `done=1`, shutdown bersih). Tes
QEMU memverifikasi render dan enumerasi perangkat keyboard/tablet, tetapi belum
membuktikan input USB guest sampai ke aplikasi. Render KMS sudah diuji pada
1280x800 dan mode alternatif 1024x768 saat boot; perubahan mode saat aplikasi
berjalan masih perlu diverifikasi. Konfigurasi tanpa DRM sudah diuji dan kembali
ke console FlowCode setelah Slint melaporkan error.

Jalankan workflow dari folder proyek:

```sh
./floworkos/scripts/build-and-test.sh
```

Prasyarat host: `make`, GCC, Flex, Bison, `bc`, Perl, `pkg-config`, library
development OpenSSL/libelf/zlib/zstd, `busybox-static`, `gzip`, `e2fsprogs`,
`truncate`, QEMU x86 dengan perangkat `bochs-display`, dan firmware `vgabios`.
Guest shutdown lewat perintah `poweroff` belum
terverifikasi; untuk smoke test, QEMU dihentikan oleh host setelah marker sukses.
Untuk prototipe Slint, tambahkan CMake 3.21+, compiler C++20, Slint C++ SDK
1.19.1, Fontconfig/DejaVu fonts, dan data `xkb-data`. SDK resmi:
[`Slint-cpp-1.19.1-Linux-x86_64.tar.gz`](https://github.com/slint-ui/slint/releases/download/v1.19.1/Slint-cpp-1.19.1-Linux-x86_64.tar.gz),
SHA-256 `fd79df65ab912a27a8877fe1a7d1142f6569d92ac3aa8a35d1e67dfb647d9222`.
Ekstrak SDK agar `lib/cmake/Slint/SlintConfig.cmake` berada di
`$HOME/.local/slint-cpp/1.19.1`, lalu jalankan:

```sh
./floworkos/scripts/build-slint-prototype.sh
python3 ./floworkos/scripts/test-slint-kms.py
```

## Tahapan

### 0. Kunci spesifikasi MVP

- [x] Tetapkan target QEMU (`q35` + TCG), boot langsung, RAM 1 GiB, 2 CPU, dan
  initramfs gzip.
- [x] Catat versi kernel, konfigurasi, dan versi alat build; jangan mengikuti
  “latest” secara otomatis saat membangun image.
- [x] Tetapkan isi minimal root filesystem dan cara melaporkan kegagalan boot
  melalui serial.
- [x] Gunakan Linux DRM/KMS langsung pada MVP tanpa X11/X.Org atau display
  server eksternal; ini adalah prototipe sementara, bukan arsitektur final.

**Lulus jika:** keputusan tersebut tercatat dan satu perintah build dapat
menghasilkan artefak image dengan versi yang jelas. **Lulus.**

### 1. Boot Linux minimal di QEMU

- [x] Siapkan konfigurasi kernel x86-64 yang minimal untuk QEMU.
- [x] Buat initramfs berisi `/init`, perangkat dasar, dan sementara BusyBox
  untuk shell serta utilitas diagnosis.
- [x] Aktifkan output console serial dan mount filesystem virtual dasar
  (`proc`, `sysfs`, dan `devtmpfs`) sesuai kebutuhan.
- [x] Jalankan image di QEMU dan pastikan error boot terlihat, bukan gagal diam-diam.

**Lulus jika:** image boot ke shell serial, menampilkan versi Linux dan keluaran
FlowCode, serta dapat dihentikan dari host. **Lulus.** Shutdown bersih dari
guest tetap menjadi pekerjaan terbuka.

### 2. Jalankan FlowCode di sistem hasil boot

- [x] Kompilasi program ELF FlowCode statis dan sertakan di root filesystem.
- [x] Jalankan demo yang menampilkan keluaran di serial.
- [x] Verifikasi demo selesai dengan exit status 0.
- [x] Uji pembacaan file fixture dan jalur error file tidak tersedia.
- [x] Periksa tidak ada dynamic runtime dependency dan trace syscall file/I/O
  pada host untuk ELF FlowCode yang sama.
- [x] Simpan contoh FlowCode dan langkah reproduksi dalam workflow build/test.

**Lulus jika:** program FlowCode dapat dijalankan dari image, bukan hanya dari
host pengembangan. **Lulus untuk demo I/O awal.** Berikutnya mulai membuat
utilitas sederhana FloworkOS dalam FlowCode dan merancang root filesystem yang
persisten.

### 3. Bentuk userland dan image yang bisa diulang

- [x] Tetapkan layout direktori v0 dan proses init sementara di ext4 root.
- [x] Tetapkan initramfs untuk prototipe dan ext4 disk virtual untuk persistensi.
- [x] Gunakan driver virtio-blk dan ext4 kernel Linux untuk perangkat QEMU.
- [x] Tambahkan console interaktif FlowCode dengan perintah `help`, `version`,
  `kernel`, dan `exit`; verifikasi interaksi serial di QEMU.
- [ ] Ganti utilitas BusyBox satu per satu dengan utilitas FlowCode hanya ketika
  FlowCode sudah punya API yang diperlukan dan penggantinya lulus tes.
- [x] Otomatiskan pembuatan image dan tes boot/persistensi dalam satu workflow.

**Lulus jika:** image dapat dibuat ulang dari sumber dan tes memastikan boot,
akses filesystem yang dipilih, serta peluncuran aplikasi FlowCode. **Baseline
ext4 dan console FlowCode lulus; penggantian utilitas BusyBox masih terbuka.**

### 4. Buktikan jalur GUI Slint langsung ke DRM/KMS

- [x] Aktifkan driver DRM Bochs dan uji inisialisasinya dengan perangkat
  `bochs-display` di QEMU tanpa X.Org.
- [x] Buat prototipe Slint fullscreen LinuxKMS dengan software renderer.
- [x] Render UI FloworkOS di QEMU pada 1280x800 tanpa X.Org.
- [x] Hubungkan UI ke worker task-counter FlowCode lewat host C++ dan NDJSON;
  UI smoke test mengirim pointer/keyboard lewat API dispatch Slint dan
  memverifikasi state serta respons worker.
- [ ] Verifikasi event dari perangkat USB keyboard/tablet guest sampai ke UI;
  event sintetis yang dikirim langsung ke Slint bukan bukti jalur perangkat.
- [x] Verifikasi Slint merender pada mode alternatif 1024x768.
- [ ] Verifikasi pergantian mode display saat aplikasi berjalan.
- [x] Uji kegagalan saat perangkat DRM tidak tersedia; Slint melaporkan error
  dan guest kembali ke console FlowCode.
- [x] Batasi adapter native pada lifecycle worker, NDJSON, validasi respons,
  dan binding callback/property; transisi state task tetap di worker FlowCode.

**Lulus jika:** satu aplikasi Slint berjalan di QEMU melalui LinuxKMS tanpa
X.Org dan FlowCode dapat memasok logika aplikasi melalui batas integrasi yang
dites.

### 5. Bangun display server/compositor FloworkOS

- [ ] Tulis spesifikasi display/window system FloworkOS milik sendiri: surface,
  ukuran/format buffer, presentasi, input, fokus, stacking, resize, dan lifecycle.
- [ ] Implementasikan server dan compositor FloworkOS menggunakan FlowCode.
- [ ] Jangan menambahkan X11/X.Org, Wayland server, atau display server eksternal.
- [ ] Jika API atau kemampuan sistem FlowCode belum cukup, kembangkan FlowCode
  beserta tes positif, negatif, dan integrasi sebelum meneruskan fitur tersebut.
- [ ] Integrasikan satu aplikasi Slint melalui FlowCode lebih dahulu; windowing
  multi-aplikasi menyusul setelah satu aplikasi stabil.
- [ ] Ganti prototipe host C++/NDJSON dengan integrasi yang dikendalikan FlowCode
  sebelum komponen tersebut dianggap bagian dari FloworkOS final.

**Lulus jika:** aplikasi dapat memakai server FloworkOS, menerima input yang
ditujukan kepadanya, menggambar ulang, dan menutup dengan bersih; subset
display FloworkOS milik sendiri yang ditetapkan lulus tes protokol dan kegagalan.

### 6. Perangkat, keamanan, dan distribusi

- [ ] Tambah dukungan perangkat fisik berdasarkan daftar perangkat sasaran dan
  driver Linux yang tersedia.
- [ ] Tetapkan model privilege, update, konfigurasi, dan pemulihan image.
- [ ] Tambahkan bootloader, image installer, serta mekanisme update setelah
  boot QEMU dan userland stabil.
- [ ] Jalankan tes regresi pada setiap image rilis dan dokumentasikan batas
  perangkat keras yang sudah diuji.

**Lulus jika:** image rilis bisa dipasang atau dijalankan dengan langkah
terdokumentasi, dapat diperbarui/dipulihkan, dan lulus tes pada perangkat sasaran.

## Aturan perubahan dan verifikasi

- Jangan mulai tahap berikutnya sebelum kriteria tahap aktif lulus.
- Setiap perubahan FlowCode yang diperlukan FloworkOS harus disertai contoh
  FlowCode dan tes regresi di proyek FlowCode.
- Catat perintah build, versi kernel/toolchain, konfigurasi, hasil tes, dan
  checksum artefak image.
- Uji pertama di QEMU; jangan menganggap boot di QEMU sebagai bukti dukungan
  perangkat fisik.
- Jangan menambah installer, banyak arsitektur, dukungan aplikasi lama, atau
  fitur desktop luas sebelum MVP dan GUI satu aplikasi terbukti.