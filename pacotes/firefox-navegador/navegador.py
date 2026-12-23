#!/usr/bin/env python3
"""Leva o Firefox inteiro a este Linux. Uso: navegador.py PASTA_DO_CODIGO

Vem depois de ../firefox-nativo/adaptar.py, que cuida do motor de JavaScript.
"""
import pathlib
import re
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
trocar(
    "ipc/chromium/src/base/process_util_linux.cc",
    ("pid_t Fork() { return fork(); }", "pid_t Fork() { errno = ENOSYS; return -1; }"),
)
trocar("nsprpub/pr/src/md/unix/uxproces.c", ("process->md.pid = fork();", "process->md.pid = (errno = ENOSYS, -1);"))
trocar("third_party/llama.cpp/ggml/src/ggml-c.c", ("const int child_pid = fork();", "const int child_pid = -1;"))

# ---- Um executável só -------------------------------------------------------
# Sem dlopen(), toda SharedLibrary vira biblioteca estática, e a libxul entra
# inteira no programa firefox.
trocar(
    "python/mozbuild/mozbuild/frontend/emitter.py",
    (
        '        is_framework = context.get("IS_FRAMEWORK")\n\n        soname = context.get("SONAME")\n',
        '        is_framework = context.get("IS_FRAMEWORK")\n\n        soname = context.get("SONAME")\n\n'
        '        tudo_estatico = context.config.substs.get("TARGET_CPU") == "wasm32"\n'
        "        if tudo_estatico:\n            shared_lib = shared_name = soname = None\n",
    ),
    (
        '            symbols_file = context.get("SYMBOLS_FILE")\n',
        '            symbols_file = None if tudo_estatico else context.get("SYMBOLS_FILE")\n',
    ),
)
trocar(
    "toolkit/library/build/moz.build",
    ('if CONFIG["COMPILE_ENVIRONMENT"]:', 'if CONFIG["COMPILE_ENVIRONMENT"] and CONFIG["TARGET_CPU"] != "wasm32":'),
)
(raiz / "toolkit/library/vazio.list").write_text("")
trocar(
    "toolkit/library/moz.build",
    (
        '    GeneratedFile(\n        "buildid.cpp", script="gen_buildid.py", inputs=["!build/%s.list" % libxul_list]\n    )',
        '    GeneratedFile("buildid.cpp", script="gen_buildid.py", inputs=["vazio.list"])',
    ),
)
trocar(
    "browser/app/moz.build",
    (
        'browser_linkage = "standalone"\n',
        'browser_linkage = "standalone"\nif CONFIG["TARGET_CPU"] == "wasm32":\n'
        '    browser_linkage = "dependent"\n    LDFLAGS += [\n'
        '        TOPSRCDIR + "/libmmapzinho.a",\n        "-L" + TOPSRCDIR + "/bib-gtk",\n        "-Wl,--max-memory=4294967296",\n'
        '        "-Wl,--error-limit=0",\n    ]\n',
    ),
)
# O NSS carregaria o softoken com dlopen(); a versão estática já existe.
trocar("security/nss/lib/nss/nss.gyp", ("pk11wrap.gyp:pk11wrap'", "pk11wrap.gyp:pk11wrap_static'"))
trocar(
    "security/nss/nss.gyp",
    ("            'cmd/certutil/certutil.gyp:certutil',\n", ""),
    ("            'cmd/pk12util/pk12util.gyp:pk12util',\n", ""),
)

# ---- C e C++ ----------------------------------------------------------------
trocar("config/external/icu/data/icu_data.S", ("__wasi__", "__wasm__"))
trocar(
    "ipc/chromium/src/third_party/libevent/linux/event2/event-config.h",
    ("#define EVENT__SIZEOF_TIME_T 4", "#define EVENT__SIZEOF_TIME_T 8"),
)
trocar(
    "third_party/sqlite3/src/moz.build",
    ("DEFINES['SQLITE_ENABLE_CARRAY'] = 1", "DEFINES['SQLITE_ENABLE_CARRAY'] = 1\n\nif CONFIG['TARGET_CPU'] == 'wasm32':\n    DEFINES['HAVE_MREMAP'] = 0"),
)
trocar(
    "third_party/abseil-cpp/absl/base/internal/direct_mmap.h",
    (
        "#if defined(__i386__) || defined(__ARM_ARCH_3__)",
        "#if defined(__wasm__)\n  return ::mmap(start, length, prot, flags, fd, offset);\n"
        "#elif defined(__i386__) || defined(__ARM_ARCH_3__)",
    ),
    (
        "  return static_cast<int>(syscall(SYS_munmap, start, length));",
        "#if defined(__wasm__)\n  return ::munmap(start, length);\n#else\n"
        "  return static_cast<int>(syscall(SYS_munmap, start, length));\n#endif",
    ),
)
trocar(
    "third_party/abseil-cpp/absl/debugging/internal/examine_stack.cc",
    ("    ucontext_t* context = reinterpret_cast<ucontext_t*>(vuc);\n#if defined(__aarch64__)",
     "#if defined(__wasm__)\n    return nullptr;\n#else\n    ucontext_t* context = reinterpret_cast<ucontext_t*>(vuc);\n#endif\n"
     "#if defined(__wasm__)\n#elif defined(__aarch64__)"),
)
trocar(
    "toolkit/components/resistfingerprinting/nsUserCharacteristics.cpp",
    ("    case FE_DOWNWARD:", "#ifdef FE_DOWNWARD\n    case FE_DOWNWARD:"),
    ('      mode_str = "3";\n      break;\n', '      mode_str = "3";\n      break;\n#endif\n'),
)
# Sem js-ctypes: ele monta chamadas nativas na hora, o que o wasm não permite.
trocar(
    "toolkit/components/ctypes/ctypes.cpp",
    (
        "                                           JS::Handle<JSObject*> scope) {\n",
        "                                           JS::Handle<JSObject*> scope) {\n"
        '#ifndef BUILD_CTYPES\n  JS_ReportErrorASCII(cx, "js-ctypes is not available");\n  return false;\n#else\n',
    ),
    ("  JS::SetCTypesCallbacks(ctypes.toObjectOrNull(), &sCallbacks);\n\n  return true;\n}", "  JS::SetCTypesCallbacks(ctypes.toObjectOrNull(), &sCallbacks);\n\n  return true;\n#endif\n}"),
)

# ---- Rust -------------------------------------------------------------------
rust = raiz / "third_party/rust"


def caixote(nome, *trocas):
    """Edita todos os arquivos de um caixote de terceiros e libera a conferência."""
    pasta, mudou = rust / nome, 0
    for p in [pasta / "Cargo.toml", *pasta.rglob("*.rs")]:
        if not p.exists():
            continue
        s = novo = p.read_text()
        for a, b in trocas:
            novo = novo.replace(a, b)
        if novo != s:
            p.write_text(novo)
            mudou += 1
    if not mudou:
        sys.exit(f"{nome}: nada para trocar")
    c = pasta / ".cargo-checksum.json"
    if c.exists():
        c.write_text(re.sub(r'"files":\s*\{[^}]*\}', '"files":{}', c.read_text()))


# Estes tratam wasm32 como "dentro de um navegador". Aqui é um Unix completo.
um_unix = ('target_arch = "wasm32"', 'target_arch = "wasm64"')
for nome in ("mls-rs-core", "uniffi_core", "wgpu-core", "wgpu-hal", "wgpu-types"):
    caixote(nome, um_unix, ('not(target_family = "wasm")', "unix"))
caixote("mio", ('target_family = "wasm", not(target_os = "wasi")', 'target_family = "wasm", not(unix)'))
# Tabelas de 32 bits do ARM; no wasm quem faz as chamadas é a libc.
caixote("linux-raw-sys", ('target_arch = "arm"', 'any(target_arch = "arm", target_arch = "wasm32")'))
caixote(
    "authenticator",
    ('all(target_arch = "arm", target_endian = "little")', 'any(target_arch = "wasm32", all(target_arch = "arm", target_endian = "little"))'),
)
caixote("pkcs11-bindings", ('.allowlist_function("C_GetFunctionList")', '.allowlist_function("C_GetFunctionList")\n        .allowlist_type("CK_.*")'))
trocar("servo/components/style/global_style_data.rs", ('all(unix, not(target_arch = "wasm32"))', "unix"))
caixote("tokio", um_unix, ('target_family = "wasm"', 'target_arch = "wasm64"'))
caixote(
    "rustix",
    (
        'all(target_arch = "loongarch64", target_env = "musl")\n    ))\n))]',
        'target_arch = "wasm32",\n        all(target_arch = "loongarch64", target_env = "musl")\n    ))\n))]',
    ),
    ('target_arch = "loongarch64",\n    target_arch = "csky"\n))]\nmod consts', 'target_arch = "loongarch64",\n    target_arch = "wasm32",\n    target_arch = "csky"\n))]\nmod consts'),
)
shutil.copy(aqui / "rustc-com-cache.sh", raiz / "rustc-com-cache.sh")
trocar("config/makefiles/rust.mk", ("export RUSTC_WRAPPER=$(CCACHE)", "export RUSTC_WRAPPER=$(topsrcdir)/rustc-com-cache.sh"))

trocar("widget/gtk/mozgtk/moz.build", ('["-Wl,--no-as-needed"]', "[]"), ('["-Wl,--as-needed"]', "[]"))
trocar(
    "build/gecko_templates.mozbuild",
    ('if CONFIG["MOZ_GLUE_IN_PROGRAM"] and CONFIG["CC_TYPE"]', 'if CONFIG["TARGET_CPU"] != "wasm32" and CONFIG["MOZ_GLUE_IN_PROGRAM"] and CONFIG["CC_TYPE"]'),
)
# Outro programa com o Firefox inteiro dentro; "firefox -xpcshell" faz o mesmo.
trocar("js/xpconnect/moz.build", ('DIRS += ["shell"]', 'if CONFIG["TARGET_CPU"] != "wasm32":\n    DIRS += ["shell"]'))
trocar("widget/gtk/mozgtk/mozgtk.c", ("#ifdef MOZ_X11", "#if defined(MOZ_X11) && !defined(__wasm__)"))
trocar(
    "media/libsoundtouch/src/moz.build",
    ('    SOURCES += ["/config/external/rlbox/rlbox_thread_locals.cpp"]', "    pass  # já vem de config/external/rlbox"),
)
trocar("ipc/chromium/src/third_party/moz.build", ("            'libevent/epoll_sub.c',\n", ""))
p = raiz / "mfbt/Assertions.cpp"
p.write_text(p.read_text() + (aqui / "fim_de_thread.inc").read_text())

# --- O que só apareceu ao ligar ---

# Os interceptadores acham a função de verdade com dlsym().
trocar("mozglue/moz.build", ('DIRS += ["interposers"]', 'DIRS += [] if CONFIG["TARGET_CPU"] == "wasm32" else ["interposers"]'))

# Um processo só: nem rede nem abas à parte.
trocar(
    "netwerk/base/nsIOService.cpp",
    ("  sUseSocketProcess = false;\n\n  if (PR_GetEnv", "  sUseSocketProcess = false;\n#if defined(__wasm__)\n  return false;\n#endif\n\n  if (PR_GetEnv"),
)
trocar(
    "toolkit/xre/nsAppRunner.cpp",
    (
        "  gBrowserTabsRemoteAutostart = true;\n  E10sStatus status = kE10sEnabledByDefault;\n",
        "#if defined(__wasm__)\n  gBrowserTabsRemoteStatus = kE10sForceDisabled;\n"
        "  return gBrowserTabsRemoteAutostart;\n#endif\n\n"
        "  gBrowserTabsRemoteAutostart = true;\n  E10sStatus status = kE10sEnabledByDefault;\n",
    ),
)
trocar(
    "browser/components/shell/HeadlessShell.sys.mjs",
    ('browser.setAttribute("remote", "true");', 'if (Services.appinfo.browserTabsRemoteAutostart) {\n      browser.setAttribute("remote", "true");\n    }'),
)

# Sem memfd sobra o shm_open(), que precisa da pasta /dev/shm. O tamanho vai com
# uma escrita no fim: sem MMU, ftruncate() em arquivo vazio pede tudo contíguo.
trocar(
    "ipc/glue/SharedMemoryPlatform_posix.cpp",
    ('#include "prenv.h"\n', '#include "prenv.h"\n#include <sys/stat.h>\n'),
    ("    // Generic Unix: shm_open + shm_unlink\n", "    // Generic Unix: shm_open + shm_unlink\n#if defined(__wasm__)\n    mkdir(\"/dev/shm\", 01777);\n#endif\n"),
    ("#if defined(HAVE_POSIX_FALLOCATE)", "#if defined(__wasm__)\n  if (HANDLE_EINTR(pwrite(fd.get(), \"\", 1, static_cast<off_t>(aSize) - 1)) == 1) {\n    fallocateError = mozilla::Some(0);\n  }\n#elif defined(HAVE_POSIX_FALLOCATE)"),
    ("void* Platform::FindFreeAddressSpace(size_t aSize) {\n", "void* Platform::FindFreeAddressSpace(size_t aSize) {\n#if defined(__wasm__)\n  // Reservar endereços aqui seria alocar e zerar 1 GB só para uma sugestão.\n  return nullptr;\n#endif\n"),
)

# Navegar nunca muda de processo: o outro não teria como nascer.
trocar(
    "netwerk/ipc/DocumentLoadListener.cpp",
    (
        "  MOZ_DIAGNOSTIC_ASSERT(aWillSwitchToRemote);\n",
        "  MOZ_DIAGNOSTIC_ASSERT(aWillSwitchToRemote);\n\n#if defined(__wasm__)\n"
        "  *aWillSwitchToRemote = false;\n  return false;\n#endif\n",
    ),
)
trocar(
    "browser/components/tabbrowser/content/tabbrowser.js",
    (
        "remoteType = E10SUtils.PRIVILEGEDABOUT_REMOTE_TYPE;",
        "remoteType = gMultiProcessBrowser\n            ? E10SUtils.PRIVILEGEDABOUT_REMOTE_TYPE\n            : E10SUtils.NOT_REMOTE;",
    ),
)

# As perguntas a dlsym() sobre o GTK, respondidas por uma tabela.
(raiz / "widget/gtk/dlsym_wasm.cpp").write_text((aqui / "dlsym_wasm.cpp").read_text())
trocar(
    "widget/gtk/moz.build",
    ('    "WindowSurfaceProvider.cpp",\n]\n', '    "WindowSurfaceProvider.cpp",\n]\n\nif CONFIG["TARGET_CPU"] == "wasm32":\n    SOURCES += ["dlsym_wasm.cpp"]\n'),
)
