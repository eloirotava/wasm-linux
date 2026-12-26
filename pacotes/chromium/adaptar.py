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
