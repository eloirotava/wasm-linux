// A musl dá 128 KB de pilha a cada thread; o Chromium conta com 8 MB. Em wasm o
// estouro não dá erro: escreve por cima de outros dados. Vale antes da primeira thread.
#define _GNU_SOURCE
#include <pthread.h>
__attribute__((constructor(101))) static void pilhas(void) {
  pthread_attr_t a;
  pthread_attr_init(&a);
  if (pthread_attr_setstacksize(&a, 2 << 20) || pthread_setattr_default_np(&a)) __builtin_trap();
  pthread_attr_destroy(&a);
}
