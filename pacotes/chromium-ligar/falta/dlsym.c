// O Chromium troca algumas funções da libc pelas dele e procura as originais por
// nome. Num programa estático não há onde procurar: a lista está aqui, e o que
// não estiver nela é avisado uma vez.
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static int fecha(int fd) {
  int r = syscall(SYS_close, fd);
  return r < 0 && errno == EINTR ? 0 : r;
}

void *dlsym(void *restrict de, const char *restrict nome) {
  if (!strcmp(nome, "close")) return (void *)fecha;
  char aviso[160];
  int n = snprintf(aviso, sizeof aviso, "dlsym: não há \"%s\"\n", nome);
  if (n > 0) write(2, aviso, n < (int)sizeof aviso ? n : (int)sizeof aviso - 1);
  return 0;
}
