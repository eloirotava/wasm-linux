/* mmap() para um Linux sem ele, para programas de um processo só.
 *
 * Memória anônima vem de aligned_alloc(). Arquivo é lido para a memória; com
 * MAP_SHARED, quem mapear o mesmo arquivo recebe a mesma memória, e msync() e o
 * último munmap() a gravam de volta. Não há proteção de página: mprotect() aceita
 * e não faz nada. Outros processos não veem a memória compartilhada. */
#define _GNU_SOURCE
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define PAGINA 65536u

/* Um pedaço de memória; `vivas` conta os bytes ainda mapeados. */
struct regiao {
  struct regiao *proxima;
  char *base;
  size_t tamanho, vivas;
  int fd; /* compartilhada: cópia do descritor, que segura o arquivo e grava */
  int gravavel, compartilhada;
  dev_t dev;
  ino_t ino;
};
static struct regiao *regioes;
static pthread_mutex_t trava = PTHREAD_MUTEX_INITIALIZER;

static size_t arredonda(size_t n) { return (n + PAGINA - 1) & ~(size_t)(PAGINA - 1); }

static int le(int fd, char *p, size_t n, off_t pos) {
  while (n) {
    ssize_t r = pread(fd, p, n, pos);
    if (r < 0) { if (errno == EINTR) continue; return -1; }
    if (!r) break; /* depois do fim do arquivo, zeros */
    p += r; n -= r; pos += r;
  }
  return 0;
}

static int grava(struct regiao *r) {
  struct stat s;
  if (!r->gravavel) return 0;
  if (fstat(r->fd, &s)) return -1;
  size_t n = r->tamanho < (uint64_t)s.st_size ? r->tamanho : (size_t)s.st_size;
  for (size_t i = 0; i < n;) {
    ssize_t w = pwrite(r->fd, r->base + i, n - i, i);
    if (w < 0) { if (errno == EINTR) continue; return -1; }
    i += w;
  }
  return 0;
}

static struct regiao *nova(size_t tamanho) {
  struct regiao *r = calloc(1, sizeof *r);
  if (!r) return NULL;
  r->base = aligned_alloc(PAGINA, tamanho);
  if (!r->base) { free(r); return NULL; }
  memset(r->base, 0, tamanho);
  r->tamanho = tamanho;
  r->fd = -1;
  r->proxima = regioes;
  regioes = r;
  return r;
}

static struct regiao *acha(const char *p) {
  struct regiao *r = regioes;
  while (r && !(p >= r->base && p < r->base + r->tamanho)) r = r->proxima;
  return r;
}

void *mmap(void *onde, size_t n, int prot, int modo, int fd, off_t pos) {
  if (!n) { errno = EINVAL; return MAP_FAILED; }
  if (pos & 4095) { errno = EINVAL; return MAP_FAILED; }
  void *ret = MAP_FAILED;
  int compartilhada = (modo & MAP_TYPE) != MAP_PRIVATE;
  pthread_mutex_lock(&trava);

  if (modo & (MAP_FIXED | MAP_FIXED_NOREPLACE)) {
    /* Só dentro do que já é nosso, e só com conteúdo próprio. */
    struct regiao *r = acha(onde);
    if (!r || (char *)onde + n > r->base + r->tamanho || (modo & MAP_FIXED_NOREPLACE) ||
        (compartilhada && !(modo & MAP_ANON)))
      errno = ENOMEM;
    else {
      memset(onde, 0, n);
      if ((modo & MAP_ANON) || !le(fd, onde, n, pos)) ret = onde;
    }
  } else if (modo & MAP_ANON) {
    struct regiao *r = nova(arredonda(n));
    if (r) { r->vivas = r->tamanho; ret = r->base; } else errno = ENOMEM;
  } else if (!compartilhada) {
    struct regiao *r = nova(arredonda(n));
    if (!r) errno = ENOMEM;
    else {
      r->vivas = r->tamanho;
      if (!le(fd, r->base, n, pos)) ret = r->base;
      else { regioes = r->proxima; free(r->base); free(r); }
    }
  } else {
    struct stat s;
    if (!fstat(fd, &s)) {
      size_t fim = arredonda((size_t)pos + n);
      if ((uint64_t)s.st_size > fim) fim = arredonda(s.st_size);
      struct regiao *r = regioes;
      while (r && !(r->compartilhada && r->dev == s.st_dev && r->ino == s.st_ino && r->tamanho >= fim))
        r = r->proxima;
      if (!r && (r = nova(fim))) {
        r->compartilhada = 1; r->dev = s.st_dev; r->ino = s.st_ino;
        if (le(fd, r->base, fim, 0)) {
          regioes = r->proxima; free(r->base); free(r); r = NULL;
        }
      }
      if (r) {
        if (r->fd < 0 || ((prot & PROT_WRITE) && !r->gravavel)) {
          int copia = fcntl(fd, F_DUPFD_CLOEXEC, 0);
          if (copia >= 0) {
            if (r->fd >= 0) close(r->fd);
            r->fd = copia;
            r->gravavel = (prot & PROT_WRITE) != 0;
          }
        }
        r->vivas += arredonda(n);
        ret = r->base + pos;
      } else if (!errno) errno = ENOMEM;
    }
  }
  pthread_mutex_unlock(&trava);
  return ret;
}

int munmap(void *p, size_t n) {
  int ret = 0;
  pthread_mutex_lock(&trava);
  struct regiao *r = acha(p);
  if (!r) { errno = EINVAL; ret = -1; }
  else {
    n = arredonda(n);
    r->vivas -= n < r->vivas ? n : r->vivas;
    if (!r->vivas) {
      struct regiao **a = &regioes;
      grava(r);
      while (*a != r) a = &(*a)->proxima;
      *a = r->proxima;
      if (r->fd >= 0) close(r->fd);
      free(r->base);
      free(r);
    }
  }
  pthread_mutex_unlock(&trava);
  return ret;
}

int msync(void *p, size_t n, int modo) {
  (void)n; (void)modo;
  pthread_mutex_lock(&trava);
  struct regiao *r = acha(p);
  int ret = r ? grava(r) : 0;
  pthread_mutex_unlock(&trava);
  return ret;
}

int madvise(void *p, size_t n, int modo) {
  /* Quem pede DONTNEED em memória anônima conta com zeros na volta. */
  if (modo == MADV_DONTNEED) {
    pthread_mutex_lock(&trava);
    struct regiao *r = acha(p);
    if (r && !r->compartilhada && (char *)p + n <= r->base + r->tamanho) memset(p, 0, n);
    pthread_mutex_unlock(&trava);
  }
  return 0;
}
int posix_madvise(void *p, size_t n, int modo) { (void)p; (void)n; (void)modo; return 0; }
int mprotect(void *p, size_t n, int prot) { (void)p; (void)n; (void)prot; return 0; }
int mlock(const void *p, size_t n) { (void)p; (void)n; return 0; }
int munlock(const void *p, size_t n) { (void)p; (void)n; return 0; }
/* Sem tradução de endereços, a mesma memória não aparece em dois lugares. */
void *mremap(void *p, size_t velho, size_t novo, int modo, ...) {
  (void)p; (void)velho; (void)novo; (void)modo;
  errno = ENOSYS;
  return MAP_FAILED;
}
