// adaptune-classify: pengklasifikasi aplikasi berat (C++).
//   adaptune-classify -c PAKET   -> cetak "heavy" atau "normal"
//   adaptune-classify -l         -> daftar bawaan
// Hanya membaca nama paket dari argumen; tidak membaca berkas, tidak memakai jaringan.
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_set>
#include <vector>

static const std::unordered_set<std::string> kHeavy = {
  "com.tencent.ig", "com.pubg.imobile", "com.pubg.krmobile", "com.vng.pubgmobile", "com.rekoo.pubgm",
  "com.tencent.tmgp.pubgmhd", "com.tencent.tmgp.cod", "com.activision.callofduty.shooter", "com.garena.game.codm",
  "com.mobile.legends", "com.mobilelegends.hwag", "com.garena.game.kgtw", "com.tencent.tmgp.sgame",
  "com.dts.freefireth", "com.dts.freefiremax", "com.garena.game.df",
  "com.miHoYo.GenshinImpact", "com.HoYoverse.hkrpgoversea", "com.miHoYo.hkrpg", "com.HoYoverse.Nap", "com.miHoYo.bh3oversea",
  "com.levelinfinite.sgameGlobal", "com.proximabeta.mf.uamo", "com.netease.newspike", "com.netease.lztgglobal",
  "com.epicgames.fortnite", "com.epicgames.portal", "com.roblox.client", "com.mojang.minecraftpe",
  "com.supercell.clashofclans", "com.supercell.brawlstars", "com.supercell.clashroyale",
  "com.kurogame.wutheringwaves.global", "com.kuro.punishing.global", "com.sega.sonicdash", "com.ea.gp.apexlegendsmobilefps",
  "com.gameloft.android.ANMP.GloftA9HM", "com.gameloft.android.ANMP.GloftA8HM", "com.nianticlabs.pokemongo",
  "com.ubisoft.rainbowsixmobile.r6.fps.pvp.shooter", "com.riotgames.league.wildrift", "com.riotgames.league.teamfighttactics",
  "com.garena.game.lol", "com.tencent.lolm", "com.t2ksports.nba2k21and", "com.firsttouchgames.dls7", "com.ea.gp.fifamobile",
  "com.konami.pesam", "jp.konami.pesam", "com.igg.android.lordsmobile", "com.lilithgame.roc.gp", "com.lilithgame.igame.android.global"
};
static const std::vector<std::string> kPrefix = {
  "com.tencent.tmgp.", "com.miHoYo.", "com.HoYoverse.", "com.garena.game.", "com.levelinfinite.", "com.kurogame.", "com.proximabeta."
};

static bool valid(const std::string &p) {
  if (p.empty() || p.size() > 200) return false;
  for (char c : p) if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '_')) return false;
  return true;
}
static bool heavy(const std::string &p) {
  if (!valid(p)) return false;
  if (kHeavy.count(p)) return true;
  for (const auto &x : kPrefix) if (p.compare(0, x.size(), x) == 0) return true;
  return false;
}
int main(int argc, char **argv) {
  if (argc == 3 && !strcmp(argv[1], "-c")) { std::puts(heavy(argv[2]) ? "heavy" : "normal"); return 0; }
  if (argc == 2 && !strcmp(argv[1], "-l")) {
    for (const auto &p : kHeavy) std::puts(p.c_str());
    for (const auto &x : kPrefix) std::printf("%s*\n", x.c_str());
    return 0;
  }
  std::fprintf(stderr, "pakai: adaptune-classify -c PAKET | -l\n");
  return 2;
}
