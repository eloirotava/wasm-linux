// O que só existe em programa ELF ou no Emscripten. As classes abaixo repetem só
// a declaração das do Chromium, para o nome e os argumentos saírem iguais.
#include <memory>
#include <ostream>
#define F __attribute__((weak))
extern "C" {
F char __ehdr_start = 0;  // só é lido se dladdr() responder, e na musl estática não responde
F int _Unwind_Backtrace(int (*)(void*, void*), void*) { return 5; }  // fim da pilha
F void cpuinfo_emscripten_init(void) {}
}
namespace perfetto {
F const char* GetProducerSocket() { return "/tmp/perfetto-producer"; }
}
namespace base {
template <typename C> class basic_cstring_view { const C* p; size_t n; };
namespace debug {
class StackTrace {
  void OutputToStreamWithPrefixImpl(std::ostream*, basic_cstring_view<char>) const;
};
F void StackTrace::OutputToStreamWithPrefixImpl(std::ostream* os, basic_cstring_view<char>) const {
  *os << "(sem rastro da pilha)\n";
}
}  // namespace debug
}  // namespace base
