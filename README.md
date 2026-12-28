# AdapTune

Modul tuning realtime yang mengatur profil sendiri (Performance, Fast, Balanced, Battery Saver) berdasarkan beban dan prediksi.

## Susunan folder
```
adaptune/
├── module.prop                 identitas modul (wajib di akar)
├── customize.sh                skrip pemasangan (dipanggil manajer root)
├── service.sh                  daemon utama, jalan saat boot
├── post-fs-data.sh             pemeriksaan awal boot dan anti-bootloop
├── uninstall.sh                pemulihan saat modul dihapus
├── manual-install.sh           pemasangan untuk root sementara
├── manifest.sha256             daftar hash skrip (pemeriksaan integritas)
├── README.md
├── META-INF/                   installer standar Magisk/KernelSU/APatch
├── system/bin/adaptune         perintah terminal `adaptune`
├── webroot/                    WebUI: index.html, bind_mount.html, emoji/
├── lib/                        skrip modul (lihat pembagian di bawah)
│   └── bindmount/              fitur Bind Mount: bindmount.sh, boot_mount.sh
├── bin/  bin32/                program native arm64 / arm32 (hanya yang cocok dipasang)
├── assets/                     resolver.jar, soundfx.jar, AdapTuneOverlay.apk, rules.default.lua
├── docs/                       CHANGELOG.md, THIRD_PARTY_NOTICES.txt, FLOATING_OVERLAY_GUIDE.md
└── source/                     kode sumber dan skrip build: native, sense, zig, resolver, soundfx, overlay (hanya di ZIP)
```

Skrip di `lib/`:

| Kelompok | Berkas |
|---|---|
| Inti | `common.sh`, `process_utils.sh`, `architecture.sh`, `environment_detection.sh`, `native_binaries.sh`, `compatibility.sh`, `command_line.sh`, `config_change_handler.sh` |
| Penyetelan | `cpu_tuning.sh`, `gpu_and_thermal.sh`, `kernel_tuning.sh`, `load_curves.sh`, `profile_selection.sh`, `vendor_tweaks.sh`, `advanced_options.sh`, `network_tuning.sh`, `power_saving.sh`, `quiet_mode.sh`, `focus_mode.sh`, `harmony_mode.sh` |
| Prediksi dan pembelajaran | `load_prediction.sh`, `app_prediction.sh`, `app_learning.sh`, `app_launch_listener.sh`, `ignore_list_and_stats.sh`, `frame_source.sh`, `frame_adaptive.sh`, `charge_control.sh`, `maintenance.sh`, `app_firewall.sh` |
| Pemantauan dan status | `realtime_monitor.sh`, `self_monitor.sh`, `device_probe.sh`, `notifications.sh`, `module_description.sh` |

## Yang diatur
- Semua nilai dihitung langsung dari beban (CPU, tekanan memori, tekanan I/O, GPU, suhu); tidak ada tabel nilai per profil. Profil hanya label.
- CPU: batas bawah/atas clock per cluster, schedutil, uclamp, scheduler (nilai relatif terhadap nilai asli perangkat)
- VM: swappiness, vfs_cache_pressure, watermark_scale_factor, min_free_kbytes, page-cluster, compaction_proactiveness, extfrag_threshold, dirty_*, stat_interval
- Scheduler: cfs_bandwidth_slice, util_clamp_min, latency/granularity/migration; I/O: nr_requests, read_expire, read-ahead
- GPU dan bus memori (devfreq), I/O scheduler, VM kernel
- Pengaman termal: batas atas clock turun halus sebelum kernel melakukan throttle
- Perubahan halus: naik cepat bertahap, turun pelan
- Bind Mount (UBM): pindahkan data aplikasi ke kartu SD

## Mode Harmoni
Otomatis (tanpa pertanyaan). Fungsi AdapTune yang menyentuh node yang sama dengan modul lain dimatikan per node, bukan per modul, lalu dipulihkan ke nilai asli.
Bukti berlapis: (1) skrip .sh modul aktif lain dipindai untuk penulisan ke node yang sama, (2) daftar modul tuner dikenal menurunkan ambang bukti, (3) bukti runtime: nilai yang kita tulis ditimpa pihak lain berulang kali.
Perlindungan suhu/baterai tidak dimatikan. Modul berbentuk biner atau berkas konfigurasi tidak terbaca pemindaian; hanya bukti runtime yang bisa menangkapnya. Akurasi tinggi, bukan pasti.
Matikan di Pengaturan > Mode Harmoni (HARMONY=0 di config).

## Fitur v0.20.0
- Mode Netral (hentikan tuning, pulihkan nilai bawaan), Mode Sejuk (3 kekuatan), Idle (layar mati), perlindungan suhu/baterai dengan batas yang bisa diatur.
- Level Log: Critical (default), Error, Warning, Info, Debug, Trace. Debug/Trace kembali otomatis setelah 30 menit. Log lokal, maksimum 128 KB, tidak pernah dikirim; opsi samarkan nama paket pada ekspor.
- Tampilan mengambang (FPS dan statistik di atas game) dari menu Monitor; lihat docs/FLOATING_OVERLAY_GUIDE.md.
- RAM ringan: tanpa JVM yang hidup terus secara bawaan; kartu "Memori modul AdapTune" di menu Monitor menampilkan pemakaian nyata.
- Menu Monitor: FPS realtime, CPU, GPU, RAM, suhu, baterai, jaringan, I/O, proses teratas, rekam CSV (hanya berjalan saat halaman terbuka).
- Kontrol pengisian (opsional): jeda pengisian saat baterai panas atau mencapai batas persen, hanya bila perangkat punya node yang terbukti bisa dikendalikan; selalu dilanjutkan saat modul berhenti.
- Perawatan sekali-jalan: `adaptune clean|compile|thermal|kdiff`, firewall per aplikasi `adaptune fw ...`, pilihan algoritma TCP `adaptune tcpcc`.
- Frame Adaptif (opsional, `adaptune set FRAMEADAPT 1`): untuk setiap aplikasi yang dibuka (tanpa daftar), batas CPU/GPU digeser sedikit mengikuti kelancaran frame aplikasi itu: naik cepat bila frame terlambat, turun pelan bila stabil. Kurva beban tetap dasar; pengaman suhu/baterai didahulukan; tanpa data frame modul berjalan seperti biasa.
- Hemat daya lanjutan (opsional): batas refresh rate 60 Hz saat Hemat Baterai dan pemindaian Wi-Fi/BLE latar dimatikan. `adaptune probe` mengekspor kemampuan perangkat; `adaptune self` menampilkan beban daemon.
- Mode Senyap (default ringan): mengurangi pencatatan kernel yang tidak perlu; mode penuh juga menutup /dev/kmsg userspace dan mengecilkan buffer logcat. Dampak kecil, dapat dikembalikan.
- Mode Fokus (opsional): saat game, Jangan Ganggu dan pembatasan aplikasi latar yang kamu pilih (`adaptune focus add <paket>`); dikembalikan otomatis setelah game.
- Kompatibilitas: Android 9-17 (API 28-37). Jalankan `adaptune compat` untuk melihat kemampuan perangkat dan jalur cadangan yang dipakai.
- Tuning jaringan (opsional, default aktif): sysctl TCP aman untuk Wi-Fi dan seluler serta mode latensi rendah Wi-Fi saat game; dimatikan lewat kartu "Tuning jaringan" atau `adaptune set NETMODE 0`.
- Bahasa native: C (verify, db, wake), C++ (classify), Lua (aturan), Rust (sense), Zig (procstat, opsional), Java (resolver dan soundfx), dan shell. Mode shell tetap jalan bila biner native tidak ada.
- adaptune-sense (Rust, opsional): sensor kejadian PSI CPU/memori/IO dan uevent charger/termal; sumber di source/sense/, bangun dengan build-rust.sh. Cek dengan `adaptune sense`.
- Deskripsi modul di manajer root mengikuti status (terpasang/berjalan/berhenti) dan notifikasi siap berjalan muncul saat daemon aktif. Pengembang: vale-AI.
- Perilaku saat charging (`CHGMODE`, eksperimental, default 0 = bawaan): 1 = deteksi charger lebih luas, 2 = deteksi + batas suhu turun 2 C saat tercolok. Pengaman suhu selalu aktif.
- Anti-bootloop 3 level: (1) mode aman setelah 2 boot gagal, (2) modul dinonaktifkan setelah 4 boot gagal (bila Bind Mount aktif diganti lockdown agar data aplikasi tidak berpindah; buka dengan `adaptune unlock`), (3) panduan pemulihan di /data/adb/adaptune/RECOVERY.txt dan /data/local/tmp/ADAPTUNE-RECOVERY.txt. Hanya berlaku bila modul dimuat manajer saat boot; root sementara ditandai "Perlindungan boot: nonaktif".
- Prediksi: Holt + EWMA cepat/lambat, histeresis profil (minimal 8 siklus), metrik galat (prediksi vs tebakan naif), thermal headroom dari trip point sysfs bila ada, pembelajaran per aplikasi (apps.stat, teks lokal) untuk lama pre-boost.
- Tampilan: Sistem/Terang/Gelap, emoji bergerak 3D berbasis CSS (dijeda saat WebUI tidak terlihat, opsi Kurangi animasi).
- source/resolver/: Resolver.java + build-resolver.sh (opsional, belum diuji).

## Versi lengkap (C, C++, Lua, Java, emoji 3D)
ZIP dasar sudah jalan sendiri (shell). Untuk fitur tambahan, di Termux jalankan `sh build-full.sh <zip dasar>`; hasilnya `adaptune-<versi>-full.zip` yang dipasang menggantikan ZIP dasar. Pengguna akhir cukup memasang ZIP -full, tanpa kompilasi.
- C: `adaptune-db` (SQLite) dan `adaptune-verify` (SHA-256; modul berhenti menjalankan tuning bila berkas skrip rusak/berubah, cek dengan `adaptune verify`).
- C++: `adaptune-classify` (daftar aplikasi berat bawaan; hasilnya menambah deteksi game) beserta libc++_shared.so.
- Lua 5.4: `bin/lua` menjalankan `/data/adb/adaptune/rules.lua` setiap aplikasi dibuka; boleh mengubah tipe aplikasi dan lama pre-boost (lihat berkasnya untuk contoh).
- bin/adaptune-db: SQLite untuk statistik per aplikasi dan metrik prediksi (`adaptune apps`, `adaptune report`).
- resolver.jar: deteksi aplikasi lewat Binder; diuji otomatis saat berjalan dan jatuh ke logcat bila gagal.
- Emoji 3D Microsoft Fluent Emoji (lisensi MIT, berkas LICENSE ikut disertakan).

## Suara (v0.32.0)
Tab Suara memakai perintah standar Android (`cmd media_session`, `settings`, `setprop`) dan hanya kunci dalam daftar putih. Equalizer memakai `source/soundfx/SoundFx.java` (refleksi `android.media.audiofx`, sesi global); bangun dengan `sh add-extras.sh <zip>` di Termux. Dolby Atmos adalah teknologi berlisensi dan tidak disediakan modul.

## Paket rilis (v0.30.0)
ZIP memuat installer standar (META-INF), docs/CHANGELOG.md, dan docs/THIRD_PARTY_NOTICES.txt. Panduan menerbitkan ada di RELEASE.md (bukan bagian ZIP).

## Tampilan premium (v0.29.0)
Latar aurora bergerak, cincin cahaya dan napas pada kartu profil, indikator navigasi yang meluncur, riak sentuhan, kilau pada bilah, transisi halaman Pengaturan, dan chip yang muncul bertahap. Semua hanya memakai transform/opacity, dijeda saat WebUI tersembunyi, dan dimatikan oleh opsi "Kurangi animasi" atau pengaturan sistem.

## Bangun cepat lewat PSI (v0.28.0)
`bin/adaptune-wake` (C, opsional) mendaftarkan trigger PSI pada /proc/pressure/cpu (10% waktu tertahan dalam jendela 500 ms) dan membangunkan daemon seketika saat beban naik, sehingga reaksi tidak lagi menunggu interval tidur (sampai 4 dtk). Tanpa binary atau tanpa PSI, daemon memakai timer biasa. Ukur dengan `adaptune latency`. Tambahkan ke ZIP yang ada: `sh add-wake.sh adaptune-v0.28.0-full.zip`.

## Alat tambahan (v0.27.0)
Kesehatan modul (`adaptune doctor`), waktu per profil (`ptime`), grafik suhu, cadangan/pulihkan/reset (`backup`, `restore`, `resetcfg`), daftar abaikan aplikasi (`ignore`), deteksi ulang perangkat (`rescan`), laporan teks + salin (`reporttext`), halaman Tentang (`about`), dan peringatan panas.

## Ringan saat berjalan (v0.26.0)
- Status ke WebUI hanya ditulis saat WebUI terbuka, saat profil/pesan berubah, atau tiap 5 siklus (detak). Sebelumnya tiap siklus (2 fork: date + mv).
- Jeda antar siklus tanpa membuat proses baru bila shell mendukung `read -t` (mksh; diuji otomatis saat start, jika tidak akurat kembali ke `sleep`).
- Hasil klasifikasi aplikasi di-cache sehingga peluncuran ulang tidak memanggil binary C++ dan grep lagi.
- Prioritas proses rendah (renice 10) sudah dipasang sejak v0.24.

## Batas suhu dan Prediksi per aplikasi
- Beranda: penggeser batas suhu tertinggi (30–50 °C, bawaan 42). Acuan suhu baterai, pemicu awal suhu CPU (batas + 8 °C). Setelah terlewati modul turun ekstrem. Saat Mode Sejuk aktif penggeser dikunci dan daemon menolak perubahan dari luar (dicatat di log).
- Tab Prediksi: tambahkan aplikasi (paket + target FPS). Selama aplikasi dimainkan, modul mencatat min/maks/rata-rata CPU, GPU, RAM, tekanan storage, latensi storage, FPS untuk keadaan "sebelum" (Mode Netral) dan "sesudah" (modul aktif), serta bottleneck saat ini. Metrik yang tidak terbaca tampil "tidak tersedia". Ini perkiraan dari sesi terukur, bukan jaminan. FPS memakai selisih frame gfxinfo dan hanya terbaca untuk aplikasi yang memakainya.

## Pemasangan per jenis root
- **Magisk / KernelSU / APatch**: pasang ZIP lewat manajer, reboot. Anti-bootloop dan mulai otomatis aktif. WebUI tampil di manajer yang mendukungnya (KernelSU, APatch; Magisk v28.1+; atau aplikasi KsuWebUI).
- **Root sementara**: ekstrak ZIP, jalankan `su -c 'sh manual-install.sh'`, lalu setelah setiap reboot `su -c "adaptune start"`. Tidak ada mulai otomatis dan tidak ada perlindungan bootloop; status menampilkan "Perlindungan boot: Nonaktif". Atur lewat `adaptune set KUNCI NILAI` bila WebUI tidak tersedia.
- Belum diuji di semua jenis root; baru disimulasikan.

## Perintah terminal
`adaptune status | events | log | selftest | report | apps | fg | unlock | start | stop | restart | set | config`

## Catatan
Semua nilai asli disimpan dan dikembalikan saat modul dimatikan atau dihapus.
Profil tidak bisa diubah pengguna; modul memilihnya sendiri.
