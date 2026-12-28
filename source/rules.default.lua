-- AdapTune rules.lua: aturan opsional per aplikasi (Lua 5.4). Berjalan HANYA saat sebuah aplikasi dibuka.
-- Argumen: arg[1] = nama paket, arg[2] = tipe saat ini (general|game|camera),
--          arg[3] = rata-rata beban aplikasi dari riwayat (0 bila belum ada)
-- Cetak "boost=N" (lama pre-boost, 0..30 siklus) dan/atau "type=game|general|camera".
-- Tidak mencetak apa pun = tidak mengubah apa pun. Kesalahan pada berkas ini diabaikan modul.
local pkg, typ, avg = arg[1] or "", arg[2] or "general", tonumber(arg[3]) or 0

-- Contoh (hapus tanda -- di depan untuk memakai):
-- if pkg == "com.contoh.game" then print("type=game"); print("boost=15") end
-- if pkg:find("^com%.android%.chrome") then print("boost=6") end
-- if avg >= 70 then print("boost=14") end
