// O Chromium troca algumas funções da libc pelas dele e procura as originais por
// nome. Num programa estático não há onde procurar: a lista está aqui, e o que
// não estiver nela é avisado uma vez.
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

// A localtime_r() da musl pelo outro nome dela; o Chromium toma o primeiro.
struct tm *__localtime_r(const time_t *restrict, struct tm *restrict);
static struct tm *hora(const time_t *t) {
  static struct tm tm;
  return __localtime_r(t, &tm);
}

// A da musl, em getaddrinfo.c.
struct addrinfo;
int maq_getaddrinfo(const char *restrict, const char *restrict, const struct addrinfo *restrict, struct addrinfo **restrict);

static int fecha(int fd) {
  int r = syscall(SYS_close, fd);
  return r < 0 && errno == EINTR ? 0 : r;
}

void *dlsym(void *restrict de, const char *restrict nome) {
  if (!strcmp(nome, "close")) return (void *)fecha;
  if (!strcmp(nome, "localtime") || !strcmp(nome, "localtime64")) return (void *)hora;
  if (!strcmp(nome, "localtime_r") || !strcmp(nome, "localtime64_r")) return (void *)__localtime_r;
  if (!strcmp(nome, "getaddrinfo")) return (void *)maq_getaddrinfo;
  char aviso[160];
  int n = snprintf(aviso, sizeof aviso, "dlsym: não há \"%s\"\n", nome);
  if (n > 0) write(2, aviso, n < (int)sizeof aviso ? n : (int)sizeof aviso - 1);
  return 0;
}
