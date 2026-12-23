/* mmap() de arquivo feito com leitura, para onde o kernel não mapeia arquivos. */
#include <errno.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <unistd.h>

static void *
mapa_lido (size_t tamanho, int fd)
{
  char *dados = malloc (tamanho);
  size_t lido = 0;

  while (dados && lido < tamanho)
    {
      ssize_t n = pread (fd, dados + lido, tamanho - lido, lido);
      if (n < 0 && errno == EINTR)
        continue;
      if (n <= 0)
        {
          free (dados);
          dados = NULL;
          break;
        }
      lido += n;
    }
  return dados ? dados : MAP_FAILED;
}

#define mmap(a, n, p, f, fd, o) mapa_lido (n, fd)
#define munmap(p, n) free (p)
