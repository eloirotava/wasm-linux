#!/usr/bin/env python3
"""Leva o Firefox inteiro a este Linux. Uso: navegador.py PASTA_DO_CODIGO

Vem depois de ../firefox-nativo/adaptar.py, que cuida do motor de JavaScript.
"""
import pathlib
import shutil
import sys

raiz = pathlib.Path(sys.argv[1])
aqui = pathlib.Path(__file__).resolve().parent


def trocar(arquivo, *trocas):
    p = raiz / arquivo
    s = p.read_text()
    for a, b in trocas:
        if a not in s:
            sys.exit(f"{arquivo}: não achei {a!r}")
        s = s.replace(a, b)
    p.write_text(s)


# Tudo num programa só: NSPR e NSS entram na libxul, como no Android.
trocar(
    "toolkit/moz.configure",
    (
        'return target.os in ("WINNT", "OSX", "iOS", "Android")\n\n\nset_config("MOZ_FOLD_LIBS"',
        'return target.cpu == "wasm32" or target.os in ("WINNT", "OSX", "iOS", "Android")\n\n\nset_config("MOZ_FOLD_LIBS"',
    ),
)
trocar(
    "build/moz.configure/toolchain.configure",
    ('    if target.kernel == "Darwin":\n        soname = []\n', '    if target.kernel == "Darwin" or target.cpu == "wasm32":\n        soname = []\n'),
)
# Web MIDI pede a ALSA, e esta máquina não tem som.
trocar(
    "toolkit/moz.configure",
    ("def midir_linux_support(target):\n", 'def midir_linux_support(target):\n    if target.cpu == "wasm32":\n        return False\n'),
)
# O bindgen usa a libclang direto e leria os cabeçalhos como se fosse x86.
trocar(
    "build/moz.configure/bindgen.configure",
    (
        '    if target.os == "Android":\n        args += android_cflags\n',
        '    if target.os == "Android":\n        args += android_cflags\n\n'
        '    if target.cpu == "wasm32":\n'
        '        args += ["--target=wasm32-unknown-linux-musl", "-fvisibility=default"]\n'
        '        args += os.environ["BINDGEN_WASM"].split()\n',
    ),
)
s = raiz / "build/moz.configure/bindgen.configure"
if "@imports(\"os\")\ndef basic_bindgen_cflags" not in s.read_text():
    trocar("build/moz.configure/bindgen.configure", ("def basic_bindgen_cflags(", '@imports("os")\ndef basic_bindgen_cflags('))

# NSPR: wasm32 tem os mesmos tamanhos de tipo que o i386.
cfg = raiz / "nsprpub/pr/include/md/_linux.cfg"
s = cfg.read_text()
inicio = s.index("#elif defined(__i386__)\n")
fim = s.index("#elif", inicio + 5)
bloco = s[inicio:fim].replace("defined(__i386__)", "defined(__wasm32__)")
bloco = bloco.replace("PR_ALIGN_OF_INT64   4", "PR_ALIGN_OF_INT64   8").replace("PR_ALIGN_OF_DOUBLE  4", "PR_ALIGN_OF_DOUBLE  8")
cfg.write_text(s[:inicio] + bloco + s[inicio:])
trocar(
    "nsprpub/pr/include/md/_linux.h",
    (
        '#else\n#error "Unknown CPU architecture"',
        '#elif defined(__wasm32__)\n#define _PR_SI_ARCHITECTURE "wasm32"\n#else\n#error "Unknown CPU architecture"',
    ),
    ("#if defined(ANDROID)\n#define NO_DLOPEN_NULL", "#if defined(ANDROID) || defined(__wasm32__)\n#define NO_DLOPEN_NULL"),
)

# Chamadas entre JavaScript e C++ de tipo só conhecido na hora.
shutil.copy(aqui / "xptcall_wasm32.cpp", raiz / "xpcom/reflect/xptcall/md/unix/xptcall_wasm32.cpp")
trocar(
    "xpcom/reflect/xptcall/md/unix/moz.build",
    ('FINAL_LIBRARY = "xul"', 'if CONFIG["TARGET_CPU"] == "wasm32":\n    SOURCES += ["xptcall_wasm32.cpp"]\n\nFINAL_LIBRARY = "xul"'),
)
argumentos = ", ".join(["uint64_t"] * 22)
antes = "#if !defined(__ia64) || \\\n    (!defined(__hpux) && !defined(__linux__) && !defined(__FreeBSD__))\n#  define STUB_ENTRY(n) NS_IMETHOD Stub##n() "
trocar(
    "xpcom/reflect/xptcall/xptcprivate.h",
    *[
        (antes + fim, f"#if defined(__wasm__)\n#  define STUB_ENTRY(n) NS_IMETHOD Stub##n({argumentos}) {fim}\n" + (antes + fim).replace("#if", "#elif", 1))
        for fim in ("= 0;", "override;")
    ],
)

# Não há fork(): nenhum processo filho para compilar.
trocar("ipc/moz.build", ('    "app",\n', ""))
