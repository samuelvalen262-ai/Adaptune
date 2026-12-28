/* adaptune-db: penyimpanan statistik AdapTune dengan SQLite.   adaptune-db BERKAS.db PERINTAH [argumen]
 *   metric PERR PBASE WH WE WN  simpan satu sampel galat prediksi (galat ensemble, galat naif, bobot Holt/EWMA/naif)
 *   commit PAKET RATA2          simpan rata-rata beban sesi aplikasi (EWMA 3:1, jumlah sesi +1)
 *   hint PAKET                  cetak rata-rata beban aplikasi (kosong bila belum ada)
 *   apps [N]                    daftar "paket|rata2|sesi", terbanyak sesi lebih dulu
 *   report                      satu baris "kunci=nilai ..." (dibaca WebUI)
 *   prune                       buang data lama (2000 sampel, 200 aplikasi)
 * Semua nilai divalidasi; SQL memakai parameter terikat. Kode keluar 0 = berhasil. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include <sqlite3.h>

static int num(const char *s, long long lo, long long hi, long long *out) {
  char *e; long long v; if (!s || !*s) return -1; errno = 0; v = strtoll(s, &e, 10);
  if (errno || *e || v < lo || v > hi) return -1;
  *out = v; return 0;
}
static int pkg_ok(const char *p) {
  size_t i, n = p ? strlen(p) : 0; if (n == 0 || n > 200) return 0;
  for (i = 0; i < n; i++) { char c = p[i]; if (!((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='.'||c=='_')) return 0; }
  return 1;
}
static int exec(sqlite3 *db, const char *sql) { char *err = NULL; int rc = sqlite3_exec(db, sql, NULL, NULL, &err); if (rc) { fprintf(stderr, "sqlite: %s\n", err ? err : "galat"); sqlite3_free(err); } return rc; }

int main(int argc, char **argv) {
  sqlite3 *db; sqlite3_stmt *st; const char *cmd; int rc = 0;
  if (argc < 3) { fprintf(stderr, "pakai: adaptune-db BERKAS PERINTAH [argumen]\n"); return 2; }
  cmd = argv[2];
  if (sqlite3_open(argv[1], &db)) { fprintf(stderr, "tidak bisa membuka %s\n", argv[1]); return 1; }
  sqlite3_busy_timeout(db, 3000);
  if (exec(db, "PRAGMA synchronous=NORMAL;"
               "CREATE TABLE IF NOT EXISTS apps(pkg TEXT PRIMARY KEY, avg INTEGER NOT NULL, n INTEGER NOT NULL, last INTEGER NOT NULL);"
               "CREATE TABLE IF NOT EXISTS metrics(id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER NOT NULL, perr INTEGER NOT NULL, pbase INTEGER NOT NULL, wh INTEGER NOT NULL, we INTEGER NOT NULL, wn INTEGER NOT NULL);")) { sqlite3_close(db); return 1; }

  if (!strcmp(cmd, "metric") && argc == 8) {
    long long v[5]; int i;
    for (i = 0; i < 5; i++) if (num(argv[3+i], 0, 1000000000000LL, &v[i])) { rc = 2; goto done; }
    sqlite3_prepare_v2(db, "INSERT INTO metrics(ts,perr,pbase,wh,we,wn) VALUES(?,?,?,?,?,?)", -1, &st, NULL);
    sqlite3_bind_int64(st, 1, (sqlite3_int64)time(NULL));
    for (i = 0; i < 5; i++) sqlite3_bind_int64(st, 2+i, v[i]);
    rc = sqlite3_step(st) == SQLITE_DONE ? 0 : 1; sqlite3_finalize(st);
  } else if (!strcmp(cmd, "commit") && argc == 5) {
    long long avg; if (!pkg_ok(argv[3]) || num(argv[4], 0, 100000, &avg)) { rc = 2; goto done; }
    sqlite3_prepare_v2(db, "INSERT INTO apps(pkg,avg,n,last) VALUES(?1,?2,1,?3) "
      "ON CONFLICT(pkg) DO UPDATE SET avg=(avg*3+?2)/4, n=n+1, last=?3", -1, &st, NULL);
    sqlite3_bind_text(st, 1, argv[3], -1, SQLITE_STATIC); sqlite3_bind_int64(st, 2, avg); sqlite3_bind_int64(st, 3, (sqlite3_int64)time(NULL));
    rc = sqlite3_step(st) == SQLITE_DONE ? 0 : 1; sqlite3_finalize(st);
  } else if (!strcmp(cmd, "hint") && argc == 4) {
    if (!pkg_ok(argv[3])) { rc = 2; goto done; }
    sqlite3_prepare_v2(db, "SELECT avg FROM apps WHERE pkg=?", -1, &st, NULL); sqlite3_bind_text(st, 1, argv[3], -1, SQLITE_STATIC);
    if (sqlite3_step(st) == SQLITE_ROW) printf("%lld\n", (long long)sqlite3_column_int64(st, 0));
    sqlite3_finalize(st);
  } else if (!strcmp(cmd, "apps") && (argc == 3 || argc == 4)) {
    long long lim = 50; if (argc == 4 && num(argv[3], 1, 1000, &lim)) { rc = 2; goto done; }
    sqlite3_prepare_v2(db, "SELECT pkg,avg,n FROM apps ORDER BY n DESC, last DESC LIMIT ?", -1, &st, NULL); sqlite3_bind_int64(st, 1, lim);
    while (sqlite3_step(st) == SQLITE_ROW) printf("%s|%lld|%lld\n", sqlite3_column_text(st, 0), (long long)sqlite3_column_int64(st, 1), (long long)sqlite3_column_int64(st, 2));
    sqlite3_finalize(st);
  } else if (!strcmp(cmd, "report") && argc == 3) {
    long long n = 0, apps = 0; double e = 0, b = 0; int has = 0;
    sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM metrics", -1, &st, NULL); if (sqlite3_step(st) == SQLITE_ROW) n = sqlite3_column_int64(st, 0); sqlite3_finalize(st);
    sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM apps", -1, &st, NULL); if (sqlite3_step(st) == SQLITE_ROW) apps = sqlite3_column_int64(st, 0); sqlite3_finalize(st);
    sqlite3_prepare_v2(db, "SELECT AVG(perr),AVG(pbase) FROM (SELECT perr,pbase FROM metrics ORDER BY id DESC LIMIT 200)", -1, &st, NULL);
    if (sqlite3_step(st) == SQLITE_ROW && sqlite3_column_type(st, 0) != SQLITE_NULL) { e = sqlite3_column_double(st, 0) / 10.0; b = sqlite3_column_double(st, 1) / 10.0; has = 1; }
    sqlite3_finalize(st);
    printf("sampel_metrik=%lld ", n);
    if (has) printf("galat_ensemble=%.1f%% galat_naif=%.1f%% ", e, b); else printf("galat_ensemble= galat_naif= ");
    printf("aplikasi_dipelajari=%lld\n", apps);
  } else if (!strcmp(cmd, "prune") && argc == 3) {
    rc = exec(db, "DELETE FROM metrics WHERE id NOT IN (SELECT id FROM metrics ORDER BY id DESC LIMIT 2000);"
                  "DELETE FROM apps WHERE pkg NOT IN (SELECT pkg FROM apps ORDER BY last DESC LIMIT 200);");
  } else { fprintf(stderr, "perintah/argumen tidak dikenal\n"); rc = 2; }
done:
  sqlite3_close(db); return rc;
}
