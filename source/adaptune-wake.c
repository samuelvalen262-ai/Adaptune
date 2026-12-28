/* adaptune-wake: membangunkan daemon AdapTune segera saat tekanan CPU (PSI) melonjak.
 * Pemakaian: adaptune-wake <pid-daemon> <stall_us> <window_us> [berkas-uji]
 * Mendaftarkan trigger PSI "some" pada /proc/pressure/cpu lalu poll(POLLPRI). Saat trigger menyala,
 * mengirim SIGWINCH ke daemon sehingga jeda tidur dibatalkan. Tanpa kerja saat sistem tenang (poll memblokir).
 * Gagal mendaftar trigger (kernel tanpa PSI / SELinux) -> keluar kode 1; daemon tetap jalan dengan timer biasa.
 * Berkas-uji: mode uji, data yang terbaca dari berkas itu (mis. FIFO) dianggap sebagai trigger. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char **argv) {
  if (argc < 4) { fprintf(stderr, "pakai: %s <pid> <stall_us> <window_us> [berkas-uji]\n", argv[0]); return 64; }
  pid_t pid = (pid_t)atoi(argv[1]);
  int stall = atoi(argv[2]), window = atoi(argv[3]);
  if (pid <= 1 || stall <= 0 || window < 500000 || window > 10000000 || stall > window) { fprintf(stderr, "argumen tidak valid\n"); return 64; }
  int test = argc > 4, fd;
  short ev;
  if (test) { fd = open(argv[4], O_RDWR | O_NONBLOCK); ev = POLLIN; }
  else {
    fd = open("/proc/pressure/cpu", O_RDWR | O_NONBLOCK); ev = POLLPRI;
    if (fd >= 0) { char b[64]; int n = snprintf(b, sizeof b, "some %d %d", stall, window); if (write(fd, b, (size_t)n + 1) < 0) { close(fd); fd = -1; } }
  }
  if (fd < 0) return 1;
  struct pollfd p = { fd, ev, 0 };
  for (;;) {
    int r = poll(&p, 1, 5000);
    if (r < 0) { if (errno == EINTR) continue; return 2; }
    if (r == 0) { if (kill(pid, 0) != 0) return 0; continue; }   /* daemon sudah tiada */
    if (p.revents & (POLLERR | POLLHUP | POLLNVAL)) return 3;
    if (p.revents & (POLLPRI | POLLIN)) {
      if (test) { char b[256]; while (read(fd, b, sizeof b) > 0) {} }
      if (kill(pid, SIGWINCH) != 0) return 0;
      usleep(100000);
    }
  }
}
