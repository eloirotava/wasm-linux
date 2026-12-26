"""Adapta o Chromium para o nosso Linux em wasm.
uso: adaptar.py PASTA_DAS_FONTES"""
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
