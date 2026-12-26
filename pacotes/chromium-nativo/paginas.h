// Páginas de memória em wasm, onde não há mmap() de verdade: só memória
// anônima, por cima de aligned_alloc(). Aceita devolver um pedaço de cada vez,
// como o Linux; a região volta ao malloc quando o último pedaço é devolvido.
#pragma once
#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

namespace paginas {
constexpr size_t kPagina = 65536;

struct Regiao {
  Regiao* proxima;
  char* base;
  size_t tamanho;
  size_t vivas;  // bytes ainda não devolvidos
};
inline Regiao* regioes = nullptr;
inline pthread_mutex_t trava = PTHREAD_MUTEX_INITIALIZER;

inline size_t Arredonda(size_t n) { return (n + kPagina - 1) & ~(kPagina - 1); }

inline Regiao* Acha(const char* p) {
  Regiao* r = regioes;
  while (r && !(p >= r->base && p < r->base + r->tamanho)) r = r->proxima;
  return r;
}

inline void* Mapeia(void* onde, size_t n, int, int modo, int fd, off_t) {
  if (!n || fd != -1 || !(modo & MAP_ANONYMOUS) || n > SIZE_MAX - kPagina) {
    errno = EINVAL;
    return MAP_FAILED;
  }
  void* ret = MAP_FAILED;
  pthread_mutex_lock(&trava);
  if (modo & MAP_FIXED) {
    // Só dentro do que já é nosso: volta a ser memória zerada.
    char* p = static_cast<char*>(onde);
    Regiao* r = Acha(p);
    if (r && n <= static_cast<size_t>(r->base + r->tamanho - p)) {
      memset(p, 0, n);
      ret = p;
    }
  } else {
    n = Arredonda(n);
    Regiao* r = static_cast<Regiao*>(malloc(sizeof(Regiao)));
    char* base = r ? static_cast<char*>(aligned_alloc(kPagina, n)) : nullptr;
    if (base) {
      memset(base, 0, n);
      *r = Regiao{regioes, base, n, n};
      regioes = r;
      ret = base;
    } else {
      free(r);
    }
  }
  pthread_mutex_unlock(&trava);
  if (ret == MAP_FAILED) errno = ENOMEM;
  return ret;
}

inline int Desmapeia(void* p, size_t n) {
  int ret = 0;
  pthread_mutex_lock(&trava);
  Regiao* r = Acha(static_cast<char*>(p));
  if (!r) {
    errno = EINVAL;
    ret = -1;
  } else {
    n = Arredonda(n);
    r->vivas -= n < r->vivas ? n : r->vivas;
    if (!r->vivas) {
      Regiao** a = &regioes;
      while (*a != r) a = &(*a)->proxima;
      *a = r->proxima;
      free(r->base);
      free(r);
    }
  }
  pthread_mutex_unlock(&trava);
  return ret;
}

inline int Protege(void*, size_t, int) { return 0; }

inline int Aconselha(void* p, size_t n, int modo) {
  // Quem pede DONTNEED em memória anônima conta com zeros na volta.
  if (modo == MADV_DONTNEED) memset(p, 0, n);
  return 0;
}
}  // namespace paginas

#define mmap paginas::Mapeia
#define munmap paginas::Desmapeia
#define mprotect paginas::Protege
#define madvise paginas::Aconselha
