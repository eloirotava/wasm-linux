/* A musl deste Linux não declara fork(), que não existe aqui. Quem o chama, em
   geral para um recurso opcional, recebe o erro ENOSYS: veja ../fork.c. */
#include_next <unistd.h>
#ifndef MAQUINA_FORK
#define MAQUINA_FORK
#ifdef __cplusplus
extern "C"
#endif
pid_t fork(void);
#endif
