
#if defined(__wasm__)
// Duas perguntas que só servem para mostrar a pilha, e aqui ela não é legível.
#  include <pthread.h>
#  include <stdlib.h>
extern "C" {
void* _Unwind_FindEnclosingFunction(void*) { return nullptr; }
uintptr_t _Unwind_GetCFA(void*) { return 0; }

// O que desmontar quando a thread acaba. A musl não tem esta função, e a
// libc++abi e o Rust contam com ela.
struct Desmonte {
  void (*mFuncao)(void*);
  void* mObjeto;
  Desmonte* mProximo;
};
static __thread Desmonte* sDesmontes;
static pthread_key_t sChave;
static pthread_once_t sUmaVez = PTHREAD_ONCE_INIT;

static void Desmonta(void*) {
  while (Desmonte* d = sDesmontes) {
    sDesmontes = d->mProximo;
    d->mFuncao(d->mObjeto);
    free(d);
  }
}
static void CriaChave() { pthread_key_create(&sChave, Desmonta); }

int __cxa_thread_atexit_impl(void (*aFuncao)(void*), void* aObjeto, void*) {
  pthread_once(&sUmaVez, CriaChave);
  Desmonte* d = static_cast<Desmonte*>(malloc(sizeof(Desmonte)));
  if (!d) {
    return -1;
  }
  *d = {aFuncao, aObjeto, sDesmontes};
  sDesmontes = d;
  pthread_setspecific(sChave, d);
  return 0;
}
}
#endif
