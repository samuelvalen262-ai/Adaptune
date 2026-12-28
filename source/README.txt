Kode sumber dan skrip build AdapTune. Folder ini hanya ada di ZIP dan dihapus saat pemasangan.

native/    C dan C++ : adaptune-db, adaptune-verify, adaptune-wake, adaptune-classify  (hasil ke bin/ dan bin32/)
sense/     Rust      : adaptune-sense                                                    (hasil ke bin/ dan bin32/)
resolver/  Java      : Resolver.java + build-resolver.sh                                  (hasil resolver.jar ke assets/)
soundfx/   Java      : SoundFx.java                                                       (hasil soundfx.jar ke assets/)
zig/       Zig       : adaptune-procstat (daftar proses teratas di Monitor)               (hasil ke bin/ dan bin32/)
overlay/   Java      : aplikasi tampilan mengambang + build-overlay.sh                    (hasil AdapTuneOverlay.apk ke assets/)

Catatan pindah folder (v7.13.0): sebelumnya folder-folder ini ada di akar ZIP (native/, sense/, resolver/, soundfx/, overlay/).
Skrip build buatan sendiri di luar ZIP (mis. build-rust.sh, build-full.sh, add-extras.sh) yang mencari folder lama harus diarahkan ke source/<nama>/,
dan hasil .jar/.apk diletakkan di assets/ (bukan resolver/, soundfx/, overlay/).
