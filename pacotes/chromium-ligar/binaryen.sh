#!/usr/bin/env bash
# O wasm-opt 134.a com uma mudança: --spill-pointers pula as funções internas do
# V8 (Builtins_*), que montam os próprios quadros na pilha.   uso: binaryen.sh PASTA
set -euo pipefail
[ ! -x "$1/bin/wasm-opt" ] || exit 0
f=$(mktemp -d); cd "$f"
git clone -q --depth 1 --branch version_134.a https://github.com/WebAssembly/binaryen.git .
python3 - <<'P'
p = "src/passes/SpillPointers.cpp"
s = open(p).read()
a = "  void doWalkFunction(Function* func) {\n"
assert s.count(a) == 1
open(p, "w").write(s.replace(a, a + '    if (func->name.startsWith("Builtins_")) {\n      return;\n    }\n'))
P
cmake -S . -B b -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DBUILD_STATIC_LIB=ON -DCMAKE_INSTALL_PREFIX="$1" > /dev/null
cmake --build b -j "$(nproc)" --target wasm-opt > b.log 2>&1 || { tail -30 b.log; exit 1; }
install -Dm755 b/bin/wasm-opt "$1/bin/wasm-opt"
"$1/bin/wasm-opt" --version
