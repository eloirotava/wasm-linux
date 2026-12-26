"""Adapta a árvore do V8 (fork v8-wasm) para o nosso Linux em wasm: o processador
é o wasm, mas o sistema é Linux, e não o Emscripten.
uso: maquina.py PASTA_DO_V8 PASTA_DESTE_ARQUIVO"""
import hashlib
import os
import stat
import sys
from pathlib import Path

raiz, aqui = Path(sys.argv[1]), Path(sys.argv[2])


def trocar(arquivo, *pares):
    p = raiz / arquivo
    s = p.read_text()
    for a, d in pares:
        if a not in s:
            sys.exit(f"{arquivo}: não achei {a!r}")
        s = s.replace(a, d)
    p.write_text(s)


# O compilador da máquina, visto pelo GN.
pasta = raiz / "build/toolchain/maquina"
pasta.mkdir(exist_ok=True)
# O sccache olha o conteúdo deste arquivo; o resumo o faz notar mudanças na ponte.
resumo = hashlib.sha256((aqui / "ponte.py").read_bytes()).hexdigest()
for nome, modo in (("maq-cc", "cc"), ("maq-cxx", "c++")):
    p = pasta / nome
    p.write_text(f'#!/bin/sh\nexec python3 -I "{aqui}/ponte.py" {modo} "$@"\n# {resumo}\n')
    p.chmod(p.stat().st_mode | stat.S_IXUSR)
(pasta / "BUILD.gn").write_text('''import("//build/toolchain/gcc_toolchain.gni")
gcc_toolchain("maquina") {
  cc = rebase_path("maq-cc", root_build_dir)
  cxx = rebase_path("maq-cxx", root_build_dir)
  ld = cxx
  ar = "llvm-ar"
  nm = "llvm-nm"
  toolchain_args = {
    current_cpu = "wasm"
    current_os = "linux"
    is_clang = true
  }
}
'''.replace("llvm-ar", os.environ["AR"]).replace("llvm-nm", os.environ["NM"]))

# As bibliotecas do clang do Google; o nosso compilador já traz as dele.
trocar("build/config/clang/BUILD.gn", ("!defined(invoker.libname) || is_wasm",
                                       '!defined(invoker.libname) || current_cpu == "wasm"'))

# "É wasm" quer dizer duas coisas no fork: o processador e o Emscripten.
trocar("gni/v8.gni", ('if (is_wasm) {\n  v8_executable_suffix = ".cjs"',
                      'if (v8_current_cpu == "wasm") {\n  v8_executable_suffix = ".cjs"'))
trocar("BUILD.gn",
       ('    if (is_wasm) {\n      ext = "o"', '    if (v8_current_cpu == "wasm") {\n      ext = "o"'),
       ('    if (is_wasm) {\n      sources += [ "$target_gen_dir/embedded.o" ]',
        '    if (v8_current_cpu == "wasm") {\n      sources += [ "$target_gen_dir/embedded.o" ]'))
for arquivo in ("src/base/build_config.h", "src/base/macros.h", "src/sandbox/segmented-table.h",
                "src/libsampler/sampler.h", "src/libsampler/sampler.cc"):
    p = raiz / arquivo
    s = p.read_text()
    for a, d in (("defined(V8_OS_EMSCRIPTEN)", "defined(__wasm__)"),
                 ("defined(V8_TARGET_OS_EMSCRIPTEN)", "defined(V8_TARGET_ARCH_WASM)"),
                 ("V8_OS_EMSCRIPTEN", "defined(__wasm__)")):
        s = s.replace(a, d)
    p.write_text(s)

# Quem instala código gerado na hora é o JavaScript da página. Aqui só há o
# interpretador: as tabelas ficam vazias e instalar é erro.
trocar("src/codegen/wasm/code-dispatch-wasm.cc", (
    "#include <emscripten/em_js.h>\n#include <emscripten/heap.h>\n",
    '''#if defined(__EMSCRIPTEN__)
#include <emscripten/em_js.h>
#include <emscripten/heap.h>
#else
#include <stdint.h>
#include <stddef.h>
template <typename T>
static T SemCodigoGerado(const char* nome) {
  if (__builtin_strstr(nome, "Install") || __builtin_strstr(nome, "Grow")) __builtin_trap();
  return T();
}
#define EM_JS(tipo, nome, parametros, ...) \\
  static tipo nome parametros { return SemCodigoGerado<tipo>(#nome); }
static size_t emscripten_get_heap_max() { return 0xffff0000u; }
#endif
'''))

# A musl daqui não tem mremap().
trocar("src/base/platform/platform-linux.cc", ("#undef MAP_TYPE\n", '''#undef MAP_TYPE
#if defined(__wasm__)
#ifndef MREMAP_MAYMOVE
#define MREMAP_MAYMOVE 1
#define MREMAP_FIXED 2
#endif
static void* mremap(void*, size_t, size_t, int, ...) {
  errno = ENOSYS;
  return MAP_FAILED;
}
#endif
'''))
