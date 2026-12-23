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
    mfbt/TaggedAnonymousMemory.h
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
