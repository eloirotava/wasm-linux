"""Adapta a árvore do Firefox ao Linux em wasm: sem mmap, com threads e processos.

O código já tem um caminho sem mmap, escrito para o WASI. Aqui ele passa a valer
para todo wasm, menos onde também desligaria o que este Linux tem.
uso: adaptar.py PASTA_DO_CÓDIGO
"""
import re
import sys
from pathlib import Path

raiz = Path(sys.argv[1])


def trocar(arquivo, *pares):
    caminho = raiz / arquivo
    texto = caminho.read_text()
    for antes, depois in pares:
        if antes not in texto:
            sys.exit(f"{arquivo}: não achei {antes!r}")
        texto = texto.replace(antes, depois)
    caminho.write_text(texto)


# Sem mmap: o caminho do WASI serve inteiro.
for arquivo in """
    js/src/gc/Memory.cpp
    js/src/vm/ArrayBufferObject.cpp
    js/src/vm/SharedArrayObject.cpp
    js/src/vm/TypedArrayObject.cpp
    js/src/vm/JSONPrinter.cpp
    js/src/vm/JSONPrinter.h
    js/src/jit/ProcessExecutableMemory.cpp
    js/src/wasm/WasmSignalHandlers.cpp
    js/src/shell/OSObject.cpp
    mfbt/Poison.cpp
    mozglue/misc/MmapFaultHandler.cpp
    mozglue/misc/MmapFaultHandler.h
""".split():
    trocar(arquivo, ("__wasi__", "__wasm__"))

# O shell usa mmap e fork, mas dorme e espera como em qualquer Linux.
caminho = raiz / "js/src/shell/js.cpp"
texto = caminho.read_text()
texto = re.sub(r"#(\s*)ifndef __wasi__", r"#\1ifndef __wasm__", texto)
texto = texto.replace(
    "#ifndef __wasm__\n#  include <signal.h>", "#ifndef __wasi__\n#  include <signal.h>"
)
caminho.write_text(texto)

# Aqui, ao contrário do WASI, dup() existe.
for arquivo in ("mfbt/UniquePtrExtensions.h", "mfbt/UniquePtrExtensions.cpp"):
    trocar(arquivo, ("#ifndef __wasm__", "#ifndef __wasi__"))

trocar(
    "mfbt/Assertions.h",
    (
        "#  else\n#    warning \\\n        \"Unsupported architecture",
        "#  elif defined(__wasm__)\n  // O endereço 0 é memória válida em wasm.\n"
        "  (void)aAddress;\n  (void)aLine;\n  __builtin_trap();\n"
        "#  else\n#    warning \\\n        \"Unsupported architecture",
    ),
)

trocar(
    "mfbt/Assertions.h",
    ("defined(MOZILLA_INTERNAL_API)) && \\\n    !defined(__wasi__)", "defined(MOZILLA_INTERNAL_API)) && \\\n    !defined(__wasm__)"),
)

# O wasm não deixa um programa ver o endereço de quem o chamou.
trocar(
    "mozglue/misc/StackWalk.h",
    (
        "#define CallerPC() __builtin_extract_return_addr(__builtin_return_address(0))",
        "#if defined(__wasm__)\n#define CallerPC() nullptr\n#else\n"
        "#define CallerPC() __builtin_extract_return_addr(__builtin_return_address(0))\n#endif",
    ),
)

# Ao quebrar, o Rust lista a pilha. Aqui ninguém consegue lê-la: responde "acabou"
# (_URC_END_OF_STACK). O resto do que ele pede já vem na libc++abi.
trocar(
    "mfbt/Assertions.cpp",
    (
        "MOZ_BEGIN_EXTERN_C\n",
        "MOZ_BEGIN_EXTERN_C\n\n#if defined(__wasm__)\n"
        "int _Unwind_Backtrace(int (*)(void*, void*), void*) { return 5; }\n#endif\n",
    ),
)

# Memória etiquetada é um mmap com nome: sem um, não há o outro.
trocar(
    "mfbt/TaggedAnonymousMemory.h",
    ("__wasi__", "__wasm__"),
    ("#  ifdef XP_LINUX", "#  if defined(XP_LINUX) && !defined(__wasm__)"),
    ('#  include "mozilla/Types.h"', '#  include "mozilla/Assertions.h"\n#  include "mozilla/Types.h"'),
)
trocar("mfbt/TaggedAnonymousMemory.cpp", ("#ifdef XP_LINUX", "#if defined(XP_LINUX) && !defined(__wasm__)"))

# Chamar o perf pede fork(); -1 leva ao erro que o código já trata.
trocar(
    "js/src/builtin/Profilers.cpp",
    ("pid_t childPid = fork();", "#  if defined(__wasm__)\n  pid_t childPid = -1;\n#  else\n  pid_t childPid = fork();\n#  endif"),
)
trocar(
    "js/src/shell/js.cpp",
    ('#ifdef __wasi__\n    MOZ_CRASH("WASI doesn\'t support wasm");', '#ifdef __wasm__\n    MOZ_CRASH("sem fork não há outro processo para compilar");'),
)

# A musl só conhece a pilha das outras threads; a da principal vem do ligador.
trocar(
    "js/src/util/NativeStack.cpp",
    (
        "#else  // __wasi__\n\nvoid* js::GetNativeStackBaseImpl() {\n",
        '#else  // __wasi__\n\n#  if defined(__wasm__)\nextern "C" char __stack_high;\n#  endif\n\n'
        "void* js::GetNativeStackBaseImpl() {\n"
        "#  if defined(__wasm__)\n  if (gettid() == getpid()) {\n    return &__stack_high;\n  }\n#  endif\n",
    ),
    ("#include \"util/NativeStack.h\"", "#include \"util/NativeStack.h\"\n#if defined(__wasm__)\n#  include <unistd.h>\n#endif"),
)

# Configuração: wasm32-unknown-linux-musl é um Linux, com o ligador do wasm.
trocar(
    "build/moz.configure/init.configure",
    ('allow_wasi=(project == "js"))', "allow_wasi=True)"),
)
trocar(
    "build/moz.configure/flags.configure",
    ('    if target.os == "WASI":\n        return []', '    if target.os == "WASI" or target.cpu == "wasm32":\n        return []'),
    (
        'if building_with_gnu_compatible_cc and target.kernel not in ("Darwin", "WASI"):',
        'if (\n        building_with_gnu_compatible_cc\n        and target.kernel not in ("Darwin", "WASI")\n'
        '        and target.cpu != "wasm32"\n    ):',
    ),
)
# A libc++ declara símbolos visíveis, o que não combina com o pragma do gcc_hidden.h.
trocar(
    "build/moz.configure/toolchain.configure",
    (
        'if target.kernel in ("Darwin", "FreeBSD", "OpenBSD"):\n            return ("-fvisibility=hidden"',
        'if target.cpu == "wasm32" or target.kernel in ("Darwin", "FreeBSD", "OpenBSD"):\n            return ("-fvisibility=hidden"',
    ),
)
# uintptr_t é unsigned long em wasm32, e o PRIxPTR da musl é "x": só um aviso.
trocar("js/src/js-cxxflags.mozbuild", ('+= ["-Werror=format"]', '+= ["-Wno-error=format"]'))
# A biblioteca padrão do Rust deste alvo vem sem bitcode, e o LTO pede.
trocar(
    "config/makefiles/rust.mk",
    ("cargo_rustc_flags += -Clto$(if $(filter full,$(MOZ_LTO_RUST_CROSS)),=fat)\n", ""),
)
# O conferidor de estilo da Mozilla lê os testes, que o default.nix deixa de fora.
trocar(
    "js/src/build/moz.build",
    ('if CONFIG["ENABLE_TESTS"] or CONFIG["JS_STANDALONE"]:', 'if CONFIG["ENABLE_TESTS"]:'),
)
# Neste Linux todo programa é estático, com a libc++ dentro.
trocar(
    "build/moz.configure/flags.configure",
    ('    die("Firefox does not support linking statically with libstdc++")', "    pass"),
)
trocar(
    "build/moz.configure/toolchain.configure",
    (
        '    if target.os == "WASI":\n        return\n',
        '    if target.os == "WASI" or target.cpu == "wasm32":\n        return\n',
    ),
)
