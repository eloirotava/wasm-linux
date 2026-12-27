// PROVISÓRIO: mostra o nó de transformação quando o cache dele (campo 224) é inválido.
#include <stdio.h>
#include <stdint.h>
#include <string.h>
extern "C" {
extern char _ZTVN5blink26TransformPaintPropertyNodeE[], _ZTVN5blink31TransformPaintPropertyNodeAliasE[];
const void* __real__ZNK5blink26TransformPaintPropertyNode17GetTransformCacheEv(const void*);
static void mostra(const char* n, uint32_t p, int palavras) {
  fprintf(stderr, "SONDA %s %08x:", n, p);
  uint32_t fim = __builtin_wasm_memory_size(0) * 65536u;
  if (p < 1024 || (p & 3) || (fim && p + palavras * 4 > fim)) { fprintf(stderr, " fora\n"); return; }
  for (int i = -1; i < palavras; i++) { uint32_t v; memcpy(&v, (void*)(p + i * 4), 4); fprintf(stderr, "%s%08x", i % 8 ? " " : "\nSONDA   ", v); }
  fprintf(stderr, "\n");
}
const void* __wrap__ZNK5blink26TransformPaintPropertyNode17GetTransformCacheEv(const void* no) {
  uint32_t p = (uint32_t)no, c, vt;
  memcpy(&c, (char*)no + 224, 4); memcpy(&vt, no, 4);
  if ((p & 3) || (c & 3) || vt != (uint32_t)_ZTVN5blink26TransformPaintPropertyNodeE + 8) {
    static int n;
    if (n++ < 4) {
      fprintf(stderr, "SONDA vtable do no=%08x apelido=%08x quem=%p\n", (unsigned)_ZTVN5blink26TransformPaintPropertyNodeE + 8, (unsigned)_ZTVN5blink31TransformPaintPropertyNodeAliasE + 8, __builtin_frame_address(0));
      mostra("no", p, 64); uint32_t pai; memcpy(&pai, (char*)no + 20, 4); mostra("pai", pai, 60);
      mostra("pilha", (uint32_t)__builtin_frame_address(0) & ~3u, 160);
      fflush(stderr);
    }
  }
  return __real__ZNK5blink26TransformPaintPropertyNode17GetTransformCacheEv(no);
}
}
