/* adaptune-verify: pemeriksa integritas berkas modul (SHA-256 buatan sendiri, tanpa pustaka luar).
 *   adaptune-verify --hash BERKAS     -> cetak SHA-256 heksadesimal
 *   adaptune-verify MANIFEST          -> periksa baris "hash  jalur" (jalur relatif terhadap folder MANIFEST)
 * Keluaran terakhir: "OK (N berkas)" atau "GAGAL (N berkas berbeda)". Kode keluar 0 = utuh, 1 = berbeda/galat, 2 = salah pakai. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef struct { uint32_t h[8]; uint64_t len; unsigned char buf[64]; size_t n; } sha_t;
static const uint32_t K[64] = {
0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
#define ROR(x,n) (((x)>>(n))|((x)<<(32-(n))))
static void block(sha_t *s, const unsigned char *p) {
  uint32_t w[64], a, b, c, d, e, f, g, h, t1, t2; int i;
  for (i = 0; i < 16; i++) w[i] = ((uint32_t)p[i*4]<<24)|((uint32_t)p[i*4+1]<<16)|((uint32_t)p[i*4+2]<<8)|p[i*4+3];
  for (i = 16; i < 64; i++) { uint32_t s0 = ROR(w[i-15],7)^ROR(w[i-15],18)^(w[i-15]>>3), s1 = ROR(w[i-2],17)^ROR(w[i-2],19)^(w[i-2]>>10); w[i] = w[i-16]+s0+w[i-7]+s1; }
  a=s->h[0]; b=s->h[1]; c=s->h[2]; d=s->h[3]; e=s->h[4]; f=s->h[5]; g=s->h[6]; h=s->h[7];
  for (i = 0; i < 64; i++) {
    t1 = h + (ROR(e,6)^ROR(e,11)^ROR(e,25)) + ((e&f)^(~e&g)) + K[i] + w[i];
    t2 = (ROR(a,2)^ROR(a,13)^ROR(a,22)) + ((a&b)^(a&c)^(b&c));
    h=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
  }
  s->h[0]+=a; s->h[1]+=b; s->h[2]+=c; s->h[3]+=d; s->h[4]+=e; s->h[5]+=f; s->h[6]+=g; s->h[7]+=h;
}
static void init(sha_t *s) {
  static const uint32_t i0[8] = {0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
  memcpy(s->h, i0, sizeof i0); s->len = 0; s->n = 0;
}
static void upd(sha_t *s, const unsigned char *d, size_t n) {
  s->len += n;
  while (n) { size_t k = 64 - s->n; if (k > n) k = n; memcpy(s->buf + s->n, d, k); s->n += k; d += k; n -= k; if (s->n == 64) { block(s, s->buf); s->n = 0; } }
}
static void fin(sha_t *s, char out[65]) {
  uint64_t bits = s->len * 8; unsigned char pad = 0x80, z = 0, l[8]; int i;
  upd(s, &pad, 1); while (s->n != 56) upd(s, &z, 1);
  for (i = 0; i < 8; i++) l[i] = (unsigned char)(bits >> (56 - 8*i));
  upd(s, l, 8);
  for (i = 0; i < 8; i++) sprintf(out + i*8, "%08x", s->h[i]);
  out[64] = 0;
}
static int hash_file(const char *path, char out[65]) {
  FILE *f = fopen(path, "rb"); unsigned char b[8192]; size_t n; sha_t s;
  if (!f) return -1;
  init(&s); while ((n = fread(b, 1, sizeof b, f)) > 0) upd(&s, b, n);
  if (ferror(f)) { fclose(f); return -1; }
  fclose(f); fin(&s, out); return 0;
}
int main(int argc, char **argv) {
  char hx[65];
  if (argc == 3 && !strcmp(argv[1], "--hash")) {
    if (hash_file(argv[2], hx)) { fprintf(stderr, "tidak bisa membaca %s\n", argv[2]); return 1; }
    printf("%s\n", hx); return 0;
  }
  if (argc != 2) { fprintf(stderr, "pakai: adaptune-verify --hash BERKAS | MANIFEST\n"); return 2; }
  FILE *m = fopen(argv[1], "r"); char line[1024], dir[1024], path[2048]; int total = 0, bad = 0;
  if (!m) { printf("GAGAL: manifest tidak terbaca\n"); return 1; }
  strncpy(dir, argv[1], sizeof dir - 1); dir[sizeof dir - 1] = 0;
  { char *sl = strrchr(dir, '/'); if (sl) *sl = 0; else strcpy(dir, "."); }
  while (fgets(line, sizeof line, m)) {
    char *sp, *rel; size_t L = strlen(line);
    while (L && (line[L-1] == '\n' || line[L-1] == '\r')) line[--L] = 0;
    if (L < 66) continue;
    sp = strstr(line, "  "); if (!sp || sp - line != 64) continue;
    rel = sp + 2;
    if (rel[0] == '/' || strstr(rel, "..")) { printf("DITOLAK: %s\n", rel); bad++; total++; continue; }
    snprintf(path, sizeof path, "%s/%s", dir, rel); total++;
    if (hash_file(path, hx) || strncmp(hx, line, 64)) { printf("BERBEDA: %s\n", rel); bad++; }
  }
  fclose(m);
  if (total == 0) { printf("GAGAL: manifest kosong\n"); return 1; }
  if (bad) { printf("GAGAL (%d berkas berbeda)\n", bad); return 1; }
  printf("OK (%d berkas)\n", total); return 0;
}
