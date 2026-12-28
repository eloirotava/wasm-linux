"""Adapta o Chromium para o nosso Linux em wasm.
uso: adaptar.py PASTA_DAS_FONTES"""
import shutil
import sys
from pathlib import Path

raiz = Path(sys.argv[1])


def trocar(arquivo, *pares):
    p = raiz / arquivo
    s = p.read_text()
    for a, d in pares:
        if a not in s:
            sys.exit(f"{arquivo}: não achei {a!r}")
        s = s.replace(a, d)
    p.write_text(s)


# O Rust da máquina
trocar("build/config/rust.gni",
       ('    rust_abi_target = current_cpu + "-unknown-linux-gnu"\n',
        '    if (current_cpu == "wasm") {\n'
        '      rust_abi_target = "wasm32-unknown-linux-musl"\n'
        '    } else {\n'
        '      rust_abi_target = current_cpu + "-unknown-linux-gnu"\n'
        '    }\n'),
       ('rust_target_arch = ""\nif (current_cpu == "x86") {',
        'rust_target_arch = ""\nif (current_cpu == "wasm") {\n  rust_target_arch = "wasm32"\n'
        '} else if (current_cpu == "x86") {'))
with (raiz / "build/rust/known-target-triples.txt").open("a") as f:
    f.write("wasm32-unknown-linux-musl\n")

# O Node que roda o gerador do instantâneo vem do args.gn.
trocar("v8/gni/v8.gni", ("v8_wasm_host_node = wasm_host_node", 'v8_wasm_host_node = ""'))

# A conferência de versão só vale para o Rust do Google.
trocar("build/config/compiler/BUILD.gn",
       ("toolchain_has_rust && _perform_consistency_checks",
        "toolchain_has_rust && use_chromium_rust_toolchain && _perform_consistency_checks"))

# O wasm nas listas de processadores.
trocar("third_party/angle/gni/angle.gni",
       ('current_cpu == "loong32") {', 'current_cpu == "loong32" ||\n             current_cpu == "wasm") {'))
trocar("skia/BUILD.gn",
       ('  } else if (current_cpu == "riscv64") {\n    # Conditional and empty',
        '  } else if (current_cpu == "riscv64" || current_cpu == "wasm") {\n    # Conditional and empty'))

# Sem placa de vídeo, a pasta dos drivers não importa.
p = raiz / "build/config/linux/dri/BUILD.gn"
p.write_text('config("dri") {\n  defines = [ "DRI_DRIVER_DIR=\\"/usr/lib/dri\\"" ]\n}\n')

# O toolchain do Emscripten só faz o gerador do instantâneo do V8, sem Rust.
trocar("build/config/rust.gni",
       ("custom_toolchain_supports_platform = true", "custom_toolchain_supports_platform = !is_wasm"))
# Nem rastreamento: o Perfetto tem a própria ideia do que é wasm.
trocar("v8/gni/v8.gni",
       ("v8_use_perfetto = build_with_chromium && !use_fuzzing_engine",
        "v8_use_perfetto = build_with_chromium && !use_fuzzing_engine && !is_wasm"))
# O SwiftShader é lido pelo GN, mas não compilado.
for arquivo, a in (("marl", 'assert(false, "Unhandled value for current-cpu=" + current_cpu)'),
                   ("llvm-10.0", 'assert(false, "Unsupported current_cpu")'),
                   ("llvm-16.0", 'assert(false, "Unsupported current_cpu")')):
    trocar(f"third_party/swiftshader/third_party/{arquivo}/BUILD.gn", (a, a.replace("false", 'current_cpu == "wasm"')))

# O Crubit liga Rust a C++ e só funciona com o Rust do Google. São quatro usos:
# o cbor tem versão em C++; os outros estão em substitutos/, ou não são compilados.
shutil.copytree(Path(__file__).parent / "substitutos", raiz, dirs_exist_ok=True)
trocar("build/rust/crubit/BUILD.gn",
       ('    "//build/rust/std/rules:alloc_bindings",\n    "//build/rust/std/rules:core_bindings",\n'
        '    "//build/rust/std/rules:std_bindings",\n', ''))
trocar("components/cbor/BUILD.gn",
       ("USE_CBOR_RUST=!$is_cronet_build", "USE_CBOR_RUST=false"),
       ('  if (!is_cronet_build) {\n    public_deps', '  if (false) {\n    public_deps'))
trocar("components/web_package/BUILD.gn",
       ('    "//components/web_package/signed_web_bundles/rust:signed_web_bundles_rust_bindings",\n', ''))
trocar("components/private_verification_tokens/common/BUILD.gn",
       ('      "//components/private_verification_tokens/common/athm_ffi:athm_ffi_bindings",\n', ''))
trocar("third_party/blink/renderer/platform/BUILD.gn", ('    "fonts:font_format_bindings",\n', ''))
trocar("third_party/blink/renderer/platform/fonts/opentype/font_format_check.cc",
       ('#include "base/containers/span_rust.h"\n', ''),
       ("base::SpanToRustSlice(sk_data->byteSpan())", "sk_data->byteSpan()"))

# A biblioteca padrão do nosso Rust não traz as peças que desenham a pilha.
trocar("build/rust/std/BUILD.gn",
       ("  stdlib_files += added_rust_stdlib_libs\n",
        '  stdlib_files += added_rust_stdlib_libs\n  if (current_cpu == "wasm") {\n    stdlib_files -= [\n'
        '      "addr2line",\n      "adler2",\n      "gimli",\n      "memchr",\n      "miniz_oxide",\n      "object",\n    ]\n  }\n'),
       ('    "profiler_builtins",\n    "rustc_std_workspace_alloc"', '    "rustc_std_workspace_alloc"'))
# Nem o C++ sabe ler a própria pilha: o wasm não deixa.
trocar("base/BUILD.gn",
       ('      defines += [ "USE_SYMBOLIZE" ]\n      deps += [\n        ":dwarf_helpers",\n'
        '        "//base/third_party/symbolize",\n',
        '      if (current_cpu != "wasm") {\n        defines += [ "USE_SYMBOLIZE" ]\n        deps += [\n'
        '          ":dwarf_helpers",\n          "//base/third_party/symbolize",\n        ]\n      }\n      deps += [\n'))
# Não existe libatomic: as operações atômicas são instruções do wasm.
trocar("build/config/linux/BUILD.gn",
       ('(!use_custom_libcxx || current_cpu == "mipsel")',
        '((!use_custom_libcxx && current_cpu != "wasm") || current_cpu == "mipsel")'))

# ---- O wasm como mais um processador ----
trocar("base/synchronization/lock_subtle.h",
       ('#else\n#error "Unsupported architecture for YieldProcessor()"',
        '#elif defined(__wasm__)\n  // Não há instrução de pausa.\n#else\n#error "Unsupported architecture for YieldProcessor()"'))
trocar("base/process/launch_posix.cc",
       ("defined(ARCH_CPU_RISCV_FAMILY)\n  // The stack grows downward.",
        "defined(ARCH_CPU_RISCV_FAMILY) || defined(__wasm__)\n  // The stack grows downward."))
trocar("base/process/process_metrics_posix.cc",
       ("size_t GetMallocUsageMallinfo() {\n", "size_t GetMallocUsageMallinfo() {\n#if defined(__wasm__)\n  return 0;  // A musl não tem mallinfo().\n#else\n"),
       ("(minfo.hblkhd + minfo.arena);\n", "(minfo.hblkhd + minfo.arena);\n#endif\n"))
trocar("components/update_client/update_query_params.cc",
       ('#else\n#error "unknown arch"', '#elif defined(__wasm__)\n    "wasm";\n#else\n#error "unknown arch"'))
# A musl só tem a forma antiga do resolvedor, como o OpenBSD.
trocar("net/dns/public/scoped_res_state.cc", ("BUILDFLAG(IS_OPENBSD)", "(BUILDFLAG(IS_OPENBSD) || defined(__wasm__))"))
trocar("net/dns/public/scoped_res_state.h", ("BUILDFLAG(IS_OPENBSD)", "(BUILDFLAG(IS_OPENBSD) || defined(__wasm__))"))
trocar("third_party/webrtc/rtc_base/system/arch.h",
       ("#elif defined(__EMSCRIPTEN__)", "#elif defined(__EMSCRIPTEN__) || defined(__wasm__)"))
trocar("third_party/webrtc/rtc_base/platform_thread_types.cc",
       ("#if !defined(WEBRTC_ARCH_ARM) && !defined(WEBRTC_ARCH_ARM64)",
        "#if !defined(WEBRTC_ARCH_ARM) && !defined(WEBRTC_ARCH_ARM64) && !defined(__wasm__)"))
trocar("third_party/perfetto/src/base/test/vm_test_utils.cc",
       ("#elif PERFETTO_BUILDFLAG(PERFETTO_OS_NACL)", "#elif PERFETTO_BUILDFLAG(PERFETTO_OS_NACL) || defined(__wasm__)"))
# No wasm de 32 bits, size_t é "unsigned long", diferente de uint32_t e uint64_t.
trocar("third_party/perfetto/include/perfetto/tracing/internal/track_event_legacy.h",
       ("  explicit LegacyTraceId(uint32_t raw_id) : raw_id_(raw_id) {}\n",
        "  explicit LegacyTraceId(uint32_t raw_id) : raw_id_(raw_id) {}\n"
        "#if defined(__wasm__)\n  explicit LegacyTraceId(unsigned long raw_id) : raw_id_(raw_id) {}\n#endif\n"))
trocar("third_party/fontconfig/src/src/fccompat.c",
       ("#if HAVE_RANDOM_R\n", "#if HAVE_RANDOM_R && !defined(__wasm__)\n"),
       ("#elif HAVE_RANDOM\n", "#elif HAVE_RANDOM || defined(__wasm__)\n"))
trocar("third_party/fontconfig/src/src/fcxml.c",
       ("#if HAVE_GNU_STRERROR_R\n", "#if HAVE_GNU_STRERROR_R && !defined(__wasm__)\n"),
       ("#elif HAVE_STRERROR_R\n", "#elif HAVE_STRERROR_R || defined(__wasm__)\n"))
trocar("third_party/dawn/src/utils/force_crash.h", ("EM_ASM(debugger;);", "__builtin_trap();"))

# ---- A caixa de areia do Linux ----
# As chamadas do nosso kernel têm os números do ARM64; ela compila como se fosse
# um. O programa roda com --no-sandbox: aqui não há seccomp.
for p in [*raiz.glob("sandbox/linux/**/*"), *raiz.glob("sandbox/policy/linux/*")]:
    if p.suffix not in (".cc", ".h"):
        continue
    s = novo = p.read_text()
    for nome in ("__aarch64__", "ARCH_CPU_ARM64", "ARCH_CPU_ARM_FAMILY"):
        novo = novo.replace(f"defined({nome})", f"(defined({nome}) || defined(__wasm__))")
    if novo != s:
        p.write_text(novo)
trocar("sandbox/features.gni", ('current_cpu == "arm64" ||', 'current_cpu == "arm64" || current_cpu == "wasm" ||'))
trocar("sandbox/linux/bpf_dsl/linux_syscall_ranges.h",
       ("#define MAX_PUBLIC_SYSCALL __NR_syscalls",
        "#if defined(__wasm__)\n#define MAX_PUBLIC_SYSCALL 1024u\n#else\n#define MAX_PUBLIC_SYSCALL __NR_syscalls\n#endif"))
trocar("sandbox/linux/bpf_dsl/seccomp_macros.h",
       ("#define SECCOMP_REG(_ctx, _reg) ((_ctx)->uc_mcontext.regs[_reg])\n",
        "#if defined(__wasm__)  // Não há registradores a ler.\n"
        "#define SECCOMP_REG(_ctx, _reg) (reinterpret_cast<unsigned long long*>(_ctx)[_reg])\n"
        "#else\n#define SECCOMP_REG(_ctx, _reg) ((_ctx)->uc_mcontext.regs[_reg])\n#endif\n"),
       ("#define SECCOMP_IP(_ctx) (_ctx)->uc_mcontext.pc\n",
        "#if defined(__wasm__)\n#define SECCOMP_IP(_ctx) SECCOMP_REG(_ctx, 9)\n"
        "#else\n#define SECCOMP_IP(_ctx) (_ctx)->uc_mcontext.pc\n#endif\n"))
trocar("sandbox/linux/seccomp-bpf/syscall.cc",
       ("asm(// We need", "#if !defined(__wasm__)\nasm(// We need"),
       ("    );  // asm\n", "    );  // asm\n#endif\n"),
       ("#elif (defined(__aarch64__) || defined(__wasm__))\n  intptr_t ret;",
        "#elif defined(__wasm__)\n  intptr_t ret = -ENOSYS;\n#elif defined(__aarch64__)\n  intptr_t ret;"))

# ---- O que fica de fora ----
# O relator de travamentos lê registradores e memória de outro processo.
trocar("components/crash/core/app/BUILD.gn",
       ('static_library("app") {\n', 'if (current_cpu == "wasm") {\n  static_library("app") {\n'
        '    sources = [\n      "crash_switches.cc",\n      "crash_switches.h",\n      "crashpad.h",\n'
        '      "crashpad_nenhum.cc",\n    ]\n    defines = [ "CRASH_IMPLEMENTATION" ]\n    public_deps = [ ":lib" ]\n'
        '    deps = [ "//base" ]\n  }\n} else {\n static_library("app") {\n'))
p = raiz / "components/crash/core/app/BUILD.gn"
s = p.read_text()
i = s.index("\n}\n", s.index(' static_library("app") {'))
p.write_text(s[:i] + "\n}\n" + s[i + 1:])
trocar("content/shell/BUILD.gn",
       ('    } else if (is_linux || is_chromeos) {\n      data_deps += [ "//components/crash/core/app:chrome_crashpad_handler" ]',
        '    } else if ((is_linux || is_chromeos) && current_cpu != "wasm") {\n      data_deps += [ "//components/crash/core/app:chrome_crashpad_handler" ]'))
# Não há bibliotecas .so: o que só servia a testes ou à placa de vídeo vira estático.
trocar("base/test/BUILD.gn",
       ('_target_type = "shared_library"\n', '_target_type = "shared_library"\nif (current_cpu == "wasm") {\n  _target_type = "source_set"\n}\n'),
       ('    "//third_party/perfetto:libtrace_processor",\n  ]\n  if (is_android) {',
        '    "//third_party/perfetto:libtrace_processor",\n  ]\n  if (current_cpu == "wasm") {\n'
        '    sources -= [ "tracing/test_trace_processor_impl.cc" ]\n    sources += [ "tracing/test_trace_processor_nenhum.cc" ]\n'
        '    deps -= [ "//third_party/perfetto:libtrace_processor" ]\n  }\n  if (is_android) {'))
trocar("ui/gl/BUILD.gn", ('shared_library("dummy_', 'static_library("dummy_'))
# O expat do sistema não existe; vai o que vem junto.
trocar("third_party/expat/BUILD.gn", ("(is_linux && !is_castos)", '(is_linux && !is_castos && current_cpu != "wasm")'))
trocar("chrome/BUILD.gn",  # só para o GN fechar: é do Chrome, que não compilamos
       ('binary = "$root_out_dir/libEGL.so"', 'binary = "//chrome/VERSION"'),
       ('binary = "$root_out_dir/libGLESv2.so"', 'binary = "//chrome/VERSION"'))
trocar("sandbox/linux/system_headers/linux_syscalls.h",
       ('#include "sandbox/linux/system_headers/arm64_linux_syscalls.h"\n',
        '#include "sandbox/linux/system_headers/arm64_linux_syscalls.h"\n'
        "#if defined(__wasm__)  // Sem os nomes de 32 bits, que têm os mesmos números.\n"
        + "".join(f"#undef __NR_{n}\n" for n in (
            "fcntl64", "statfs64", "fstatfs64", "truncate64", "ftruncate64", "sendfile64",
            "fstatat64", "fstat64", "mmap2", "fadvise64_64", "_llseek"))
        + "#define MADV_REMOVE 9\n#define MAP_DENYWRITE 0x0800\n#define MAP_LOCKED 0x2000\n#endif\n"))
trocar("third_party/webrtc/rtc_base/platform_thread_types.cc",
       ("#include <linux/prctl.h>\n", "#if !defined(__wasm__)  // Na musl, sys/prctl.h já traz tudo.\n#include <linux/prctl.h>\n#endif\n"))
# Dados só de leitura numa seção ELF própria: o wasm não tem nem uma coisa nem outra.
trocar("base/BUILD.gn", ("protected_memory_enabled = !is_component_build &&", 'protected_memory_enabled = current_cpu != "wasm" && !is_component_build &&'))

# ---- Segunda rodada inteira ----
# O wasm não dá acesso ao endereço de quem chamou.
trocar("base/location.cc", ("#if defined(COMPILER_MSVC)\n#define RETURN_ADDRESS()",
                           "#if defined(__wasm__)\n#define RETURN_ADDRESS() nullptr\n#elif defined(COMPILER_MSVC)\n#define RETURN_ADDRESS()"))
# intptr_t é "long" no wasm, e as operações atômicas querem "int".
trocar("base/memory/discardable_shared_memory.cc",
       ("typedef intptr_t AtomicType;\ntypedef uintptr_t UAtomicType;",
        "#if defined(__wasm__)\ntypedef int32_t AtomicType;\ntypedef uint32_t UAtomicType;\n#ifndef MADV_REMOVE\n#define MADV_REMOVE 9\n#endif\n"
        "#else\ntypedef intptr_t AtomicType;\ntypedef uintptr_t UAtomicType;\n#endif"))
trocar("base/trace_event/malloc_dump_provider.cc",
       ("  struct mallinfo info = mallinfo();\n",
        "#if defined(__wasm__)  // A musl não tem mallinfo().\n  struct { size_t arena = 0, hblkhd = 0, uordblks = 0; } info;\n"
        "#else\n  struct mallinfo info = mallinfo();\n#endif\n"))
# Sem mincore(): toda página do wasm está sempre na memória.
trocar("base/trace_event/process_memory_dump.cc",
       ("      result =\n#if BUILDFLAG(IS_AIX)\n",
        "      result =\n#if defined(__wasm__)\n          (memset(vec.data(), 1, page_count), 0);\n#elif BUILDFLAG(IS_AIX)\n"),
       ('#include "base/trace_event/process_memory_dump.h"\n',
        '#include "base/trace_event/process_memory_dump.h"\n\n#include <string.h>\n'))
trocar("net/cookies/cookie_util.cc", ("  std::string::const_iterator ", "  std::string_view::const_iterator "))
trocar("gpu/command_buffer/service/shared_image/ozone_image_backing_factory.cc",
       ("                               vulkan_context_provider\n"
        "                                   ? vulkan_context_provider->GetDeviceQueue()\n"
        "                                   : nullptr,\n", "                               nullptr,  // sem Vulkan\n"))
trocar("third_party/blink/renderer/core/clipboard/data_object_item.h",
       ("  absl::uint128            // Only valid", "  Solto<absl::uint128>     // Only valid"),
       ("namespace blink {\n", '#include "third_party/blink/renderer/platform/heap/solto.h"\n\nnamespace blink {\n'))
trocar("third_party/blink/renderer/core/editing/commands/clipboard_commands.cc",
       ("    std::optional<absl::uint128> sequence_number = 0;",
        "    Solto<std::optional<absl::uint128>> sequence_number =\n        std::optional<absl::uint128>(0);"),
       ("namespace blink {\n", '#include "third_party/blink/renderer/platform/heap/solto.h"\n\nnamespace blink {\n'))

# ---- As cinco últimas ----
for f, nomes in (("clipboard_item", ["sequence_number_"]),
                 ("clipboard_promise", ["sequence_number_at_paste_start_", "sequence_number_at_read_start_"])):
    d = "third_party/blink/renderer/modules/clipboard/"
    p = raiz / (d + f + ".h")
    s = p.read_text()
    for n in nomes:
        a = f"  std::optional<absl::uint128> {n};"
        assert a in s, n
        s = s.replace(a, f"  Solto<std::optional<absl::uint128>> {n} =\n      std::optional<absl::uint128>();")
    p.write_text(s.replace("namespace blink {\n", '#include "third_party/blink/renderer/platform/heap/solto.h"\n\nnamespace blink {\n', 1))
trocar("third_party/blink/renderer/modules/clipboard/clipboard_item.cc",
       ("sequence_number_.has_value()", "sequence_number_.valor().has_value()"),
       ("sequence_number_.value()", "sequence_number_.valor().value()"))
trocar("third_party/blink/renderer/modules/clipboard/clipboard_promise.cc",
       ("!sequence_number_at_paste_start_.has_value()", "!sequence_number_at_paste_start_.valor().has_value()"),
       ("*sequence_number_at_paste_start_)", "*sequence_number_at_paste_start_.valor())"))
# Na nossa libc++, percorrer um vector<bool> não devolve bool.
trocar("content/browser/webid/document_metadata.cc",
       ('#include "content/browser/webid/document_metadata.h"\n',
        '#include <vector>\n\n#include "mojo/public/cpp/bindings/clone_traits.h"\n\nnamespace mojo {\ntemplate <>\n'
        'struct CloneTraits<std::vector<bool>> {\n  static std::vector<bool> Clone(const std::vector<bool>& v) { return v; }\n};\n'
        '}  // namespace mojo\n\n#include "content/browser/webid/document_metadata.h"\n'))
trocar("components/permissions/permission_request_manager.cc",
       ("request_sources_map_.find(request);\n  if (iter != request_sources_map_.end()) {\n    return !iter",
        "request_sources_map_.find(\n      base::raw_ref<PermissionRequest>(const_cast<PermissionRequest&>(request)));\n"
        "  if (iter != request_sources_map_.end()) {\n    return !iter"))
trocar("sandbox/linux/seccomp-bpf-helpers/baseline_policy.cc",
       ("#if !defined(__LP64__)\n  if (sysno == __NR_fcntl64)", "#if !defined(__LP64__) && !defined(__wasm__)\n  if (sysno == __NR_fcntl64)"),
       ("#if !defined(__LP64__)\n  if (sysno == __NR_mmap2)", "#if !defined(__LP64__) && !defined(__wasm__)\n  if (sysno == __NR_mmap2)"))

# ---- Certificados ----
# Sem o NSS ninguém dizia de onde vêm as raízes: só as do próprio Chrome.
trocar("net/cert/internal/system_trust_store.cc",
       ("#if BUILDFLAG(USE_NSS_CERTS)\n\nstd::unique_ptr",
        "#if defined(__wasm__)\n\nstd::unique_ptr<SystemTrustStore> CreateSslSystemTrustStoreChromeRoot(\n"
        "    std::unique_ptr<TrustStoreChrome> chrome_root) {\n"
        "  return CreateChromeOnlySystemTrustStore(std::move(chrome_root));\n}\n\n"
        "#elif BUILDFLAG(USE_NSS_CERTS)\n\nstd::unique_ptr"))
trocar("net/BUILD.gn",
       ('    "cert/test_root_certs.cc",\n', '    "cert/test_root_certs.cc",\n    "cert/test_root_certs_builtin.cc",\n'))

# ---- Dados de idioma ----
# Para wasm o ICU pega os do Flutter (865 KB), sem formatos de data.
trocar("third_party/icu/BUILD.gn",
       ('} else if (current_cpu == "wasm") {\n  data_dir = "flutter"', '} else if (is_wasm) {\n  data_dir = "flutter"'))

# ---- Janela no X11 ----
# gbm são buffers da placa de vídeo, que a máquina não tem: só o cabeçalho.
trocar("third_party/minigbm/BUILD.gn",
       ('  pkg_config("libgbm") {\n    packages = [ "gbm" ]\n  }', '  config("libgbm") {\n    include_dirs = [ "src" ]\n  }'))
# Sem D-Bus o portal de arquivos nunca está disponível, caso que o código já prevê.
trocar("ui/ozone/platform/x11/BUILD.gn", ('      "//components/dbus",\n', ""))
trocar("ui/base/clipboard/BUILD.gn",
       ('if (is_linux && use_dbus) {\n  source_set("clipboard_util_linux")', 'if (is_linux) {\n  source_set("clipboard_util_linux")'),
       ('      "//base",\n      "//components/dbus",\n      "//net",', '      "//base",\n      "//net",'))
trocar("ui/base/clipboard/clipboard_util_linux.cc",
       ('#include "components/dbus/xdg/file_transfer_portal.h"\n', '#include "base/functional/callback.h"\n'),
       ("namespace ui::clipboard_util {\n", """namespace dbus_xdg {
struct FileTransferPortal {
  static void IsAvailable(base::OnceCallback<void(bool)> f) {
    std::move(f).Run(false);
  }
  static void RegisterFiles(std::vector<std::string>,
                            base::OnceCallback<void(std::string)> f) {
    std::move(f).Run("");
  }
  static void RetrieveFiles(
      std::string,
      base::OnceCallback<void(std::vector<std::string>)> f) {
    std::move(f).Run({});
  }
};
}  // namespace dbus_xdg

namespace ui::clipboard_util {
"""))
# Vulkan e Dawn mudariam milhares de arquivos por causa de janelas que não usam.
trocar("build_overrides/vulkan_headers.gni", ("vulkan_use_x11 = ozone_platform_x11", "vulkan_use_x11 = false"))
trocar("third_party/dawn/scripts/dawn_features.gni", ("  dawn_use_x11 = ozone_platform_x11", "  dawn_use_x11 = false"))
trocar("ui/ozone/platform/x11/native_pixmap_egl_x11_binding.cc", ("#include <GL/gl.h>\n", ""))
# Sem placa de vídeo não há buffers dela.
trocar("ui/gfx/linux/BUILD.gn",
       ('      ":drm",\n      ":gbm",\n      "//base",\n      "//components/viz/common/resources:shared_image_format",\n      "//skia",\n      "//ui/gfx:buffer_types",',
        '      "//base",\n      "//components/viz/common/resources:shared_image_format",\n      "//skia",\n      "//ui/gfx:buffer_types",'))
trocar("ui/ozone/platform/x11/BUILD.gn", ('    "//ui/gfx/linux:gbm",\n', ""))
(raiz / "ui/gfx/linux/gbm_support_x11.cc").write_text("""#include "ui/gfx/linux/gbm_support_x11.h"

#include "ui/gfx/geometry/size.h"
#include "ui/gfx/linux/gbm_buffer.h"

namespace ui {

class GbmDevice {};

GBMSupportX11* GBMSupportX11::GetInstance() {
  static base::NoDestructor<GBMSupportX11> instance;
  return instance.get();
}

GBMSupportX11::GBMSupportX11() = default;
GBMSupportX11::~GBMSupportX11() = default;

std::unique_ptr<GbmBuffer> GBMSupportX11::CreateBuffer(viz::SharedImageFormat,
                                                       const gfx::Size&,
                                                       gfx::BufferUsage) {
  return nullptr;
}

bool GBMSupportX11::CanCreateBufferForFormat(viz::SharedImageFormat) {
  return false;
}

std::unique_ptr<GbmBuffer> GBMSupportX11::CreateBufferFromHandle(
    const gfx::Size&,
    viz::SharedImageFormat,
    gfx::NativePixmapHandle) {
  return nullptr;
}

}  // namespace ui
""")

# ---- Barra de endereço ----
# O content_shell trata tudo como endereço. O que não parece um vira pesquisa.
trocar("content/shell/browser/shell_platform_delegate_views.cc",
       ('#include "base/strings/utf_string_conversions.h"\n',
        '#include "base/strings/escape.h"\n#include "base/strings/string_util.h"\n'
        '#include "base/strings/utf_string_conversions.h"\n'),
       ("""      std::string text = base::UTF16ToUTF8(url_entry_->GetText());
      GURL url(text);
      if (!url.has_scheme()) {
        url = GURL(std::string("http://") + text);
        url_entry_->SetText(base::ASCIIToUTF16(url.spec()));
      }
""", """      const std::string digitado = base::UTF16ToUTF8(url_entry_->GetText());
      const std::string text(
          base::TrimWhitespaceASCII(digitado, base::TRIM_ALL));
      if (text.empty()) {
        return true;
      }
      bool completo = text.find("://") != std::string::npos;
      for (const char* esquema : {"about:", "blob:", "chrome:", "data:",
                                  "file:", "javascript:", "view-source:"}) {
        completo = completo || base::StartsWith(
            text, esquema, base::CompareCase::INSENSITIVE_ASCII);
      }
      const std::string nome = text.substr(0, text.find_first_of("/?#"));
      const bool endereco =
          text.find(' ') == std::string::npos &&
          (nome.find('.') != std::string::npos ||
           nome.find(':') != std::string::npos || nome == "localhost");
      GURL url(completo ? text : "http://" + text);
      if (!url.is_valid() || (!completo && !endereco)) {
        url = GURL("https://www.google.com/search?q=" +
                   base::EscapeQueryParamValue(text, /*use_plus=*/true));
      }
      url_entry_->SetText(base::ASCIIToUTF16(url.spec()));
"""))
