#!/usr/bin/env bash
# O V8 em wasm, só com o interpretador (sem gerar código), a partir do fork
# github.com/BrowserPorts/v8-wasm. As rotinas embutidas saem como wasm nativo.
#   v8.sh baixar | compilar | testar   (Emscripten e Node)
#   v8.sh maquina   (o nosso Linux, dentro de `nix develop .#chromium-ambiente`)
set -eu
V8=eabb669acc3abff6e2dda872b59855b1a9842c4d
EMSDK=${EMSDK_VERSAO:-7.0.5}
base=$HOME/v8s
aqui=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$base"; cd "$base"
export PATH=$base/depot_tools:$PATH DEPOT_TOOLS_UPDATE=0
case $1 in
baixar)
  git clone -q --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git
  "$base/depot_tools/ensure_bootstrap"
  cat > .gclient <<G
solutions = [{ "name": "v8", "url": "https://github.com/BrowserPorts/v8-wasm.git@$V8",
  "deps_file": "DEPS", "managed": False,
  "custom_deps": { "v8/test/test262/data": None, "v8/test/mozilla/data": None,
    "v8/test/benchmarks/data": None, "v8/third_party/catapult": None } }]
G
  gclient sync --no-history -j8
  git clone -q --depth 1 https://github.com/emscripten-core/emsdk.git v8/third_party/emsdk-nosso
  (cd v8/third_party/emsdk-nosso && ./emsdk install "$EMSDK" && ./emsdk activate "$EMSDK" && cat .emscripten)
  python3 - <<'P'
p='v8/build/toolchain/wasm/BUILD.gn'; s=open(p).read()
s=s.replace('//third_party/emsdk/upstream','//third_party/emsdk-nosso/upstream')
s=s.replace('executable_extension = ".html"','executable_extension = ".js"')
s=s.replace('  toolchain_args = {','  extra_cppflags = "-pthread -mtail-call"\n  extra_asmflags = "-pthread -mtail-call"\n  extra_ldflags = "-pthread"\n  toolchain_args = {',1)
s=s.replace('"{{output_dir}}/{{target_output_name}}.wasm.debug.wasm",','')
open(p,'w').write(s)
# O GN recusa o wasm como alvo principal; aqui ele é o alvo.
import re
p='v8/build/config/BUILDCONFIG.gn'; s=open(p).read()
s,n=re.subn(r'(target_os == "emscripten"\) \{).*?\n\}', r'\1\n  _default_toolchain = "//build/toolchain/wasm:wasm"\n}', s, count=1, flags=re.S)
assert n==1
open(p,'w').write(s); print(s[s.index('target_os == "zos") {'):][:500])
# As exceções do C++ no mesmo formato que o setjmp: as do próprio wasm.
p='v8/build/config/compiler/BUILD.gn'; s=open(p).read()
a=s.index('config("exceptions")'); f=s.index('\n}\n',a); c=s[a:f]
assert '"-fexceptions"' in c
s=s[:a]+c.replace('"-fexceptions"','"-fwasm-exceptions"')+s[f:]
open(p,'w').write(s)
# O wasm não deixa um programa ler a própria pilha.
with open('v8/src/base/debug/stack_trace_emscripten.cc','a') as f:
  f.write("""
namespace partition_alloc::internal::base::debug {
size_t CollectStackTrace(const void** trace, size_t count) { return 0; }
}
""")
p='v8/third_party/partition_alloc/src/partition_alloc/page_allocator_internals_posix.h'; s=open(p).read()
i=s.index('\nnamespace partition_alloc'); s=s[:i]+'\n#include "partition_alloc/paginas.h"\n'+s[i:]
open(p,'w').write(s)
# O leitor de metadados do Emscripten não conhece constantes decimais.
p='v8/third_party/emsdk-nosso/upstream/emscripten/tools/webassembly.py'; s=open(p).read()
a='        case OpCode.REF_NULL:\n'; assert s.count(a)==1
s=s.replace(a,'        case OpCode.F32_CONST:\n          args.append(self.buf.read(4))\n        case OpCode.F64_CONST:\n          args.append(self.buf.read(8))\n'+a)
open(p,'w').write(s)
P
  cp "$aqui/paginas.h" v8/third_party/partition_alloc/src/partition_alloc/
  du -sh v8; df -h /
  ;;
compilar)
  cd v8
  . third_party/emsdk-nosso/emsdk_env.sh
  mkdir -p out/node
  cat > out/node/args.gn <<G
target_os = "emscripten"
target_cpu = "wasm"
use_debug_fission = false
clang_use_unsafe_buffers_plugin = false
use_allocator_shim = false
use_custom_libcxx = false
use_custom_libcxx_for_host = false
use_clang_modules = false
v8_wasm_host_node = "$EMSDK_NODE"
is_debug = false
symbol_level = 0
is_component_build = false
use_siso = false
use_remoteexec = false
clang_use_chrome_plugins = false
treat_warnings_as_errors = false
cc_wrapper = "sccache"
v8_jitless = true
v8_enable_lite_mode = false
v8_enable_webassembly = true
v8_enable_drumbrake = true
v8_enable_sparkplug = false
v8_enable_maglev = false
v8_enable_turbofan = false
v8_enable_i18n_support = false
v8_enable_temporal_support = false
v8_use_external_startup_data = false
G
  gn gen out/node
  ninja -C out/node -k 0 d8
  ls -l out/node/d8*
  ;;
testar)
  cd v8
  . third_party/emsdk-nosso/emsdk_env.sh
  cat > /tmp/t.js <<'J'
const f = (n) => (n < 2 ? n : f(n - 1) + f(n - 2));
print([1,2,3].map((x) => x * 14).join(), 2n ** 100n);
print("2026-12-25".match(/(?<ano>\d{4})/).groups.ano, JSON.stringify({ a: [1, { b: null }] }));
let t = performance.now(); f(25); print("TEMPO fib(25) " + (performance.now() - t).toFixed(0) + " ms");
J
  "$EMSDK_NODE" out/node/d8.cjs /tmp/t.js
  ;;
maquina)
  export MAQ_CC=$(command -v "$CC") MAQ_CXX=$(command -v "$CXX") AR=$(command -v "$AR") NM=$(command -v "$NM")
  python3 -I "$aqui/maquina.py" v8 "$aqui"
  cd v8
  no=$(ls -d "$PWD"/third_party/emsdk-nosso/node/*/bin/node)
  mkdir -p out/maquina
  cat > out/maquina/args.gn <<G
target_os = "linux"
target_cpu = "wasm"
custom_toolchain = "//build/toolchain/maquina:maquina"
enable_rust = false
use_glib = false
v8_snapshot_toolchain = "//build/toolchain/wasm:wasm"
v8_wasm_host_node = "$no"
use_sysroot = false
use_debug_fission = false
clang_use_unsafe_buffers_plugin = false
clang_use_chrome_plugins = false
use_allocator_shim = false
use_custom_libcxx = false
use_custom_libcxx_for_host = false
is_debug = false
symbol_level = 0
is_component_build = false
use_siso = false
use_remoteexec = false
treat_warnings_as_errors = false
cc_wrapper = "sccache"
v8_jitless = true
v8_enable_lite_mode = false
v8_enable_webassembly = true
v8_enable_drumbrake = true
v8_enable_sparkplug = false
v8_enable_maglev = false
v8_enable_turbofan = false
v8_enable_i18n_support = false
v8_enable_temporal_support = false
v8_use_external_startup_data = false
G
  gn gen out/maquina
  ninja -C out/maquina -k 0 d8
  mkdir -p /tmp/d8
  # Os caminhos da compilação viram barras, do mesmo tamanho.
  LC_ALL=C perl -0777 -pe 's{/nix/store/[0-9a-z]{32}-[-+._?=0-9A-Za-z]+}{"/" x length($&)}ge' out/maquina/d8 > /tmp/d8/d8
  chmod 755 /tmp/d8/d8; ls -l /tmp/d8
  ;;
esac
