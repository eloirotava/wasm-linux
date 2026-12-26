"""O toolchain de wasm do Chromium com o nosso Emscripten: é nele que o V8 gera o
instantâneo, rodando no Node.
uso: emscripten.py RAIZ PASTA_DO_V8 PASTA_DO_PARTITION_ALLOC"""
import sys
raiz, v8, pa = sys.argv[1:]
p=raiz+'/build/toolchain/wasm/BUILD.gn'; s=open(p).read()
s=s.replace('//third_party/emsdk/upstream','//third_party/emsdk-nosso/upstream')
s=s.replace('executable_extension = ".html"','executable_extension = ".js"')
s=s.replace('  toolchain_args = {','  extra_cppflags = "-pthread -mtail-call"\n  extra_asmflags = "-pthread -mtail-call"\n  extra_ldflags = "-pthread"\n  toolchain_args = {',1)
s=s.replace('"{{output_dir}}/{{target_output_name}}.wasm.debug.wasm",','')
open(p,'w').write(s)
# O GN recusa o wasm como alvo principal; aqui ele é o alvo.
import re
p=raiz+'/build/config/BUILDCONFIG.gn'; s=open(p).read()
s,n=re.subn(r'(target_os == "emscripten"\) \{).*?\n\}', r'\1\n  _default_toolchain = "//build/toolchain/wasm:wasm"\n}', s, count=1, flags=re.S)
assert n==1
open(p,'w').write(s); print(s[s.index('target_os == "zos") {'):][:500])
# As exceções do C++ no mesmo formato que o setjmp: as do próprio wasm.
p=raiz+'/build/config/compiler/BUILD.gn'; s=open(p).read()
a=s.index('config("exceptions")'); f=s.index('\n}\n',a); c=s[a:f]
t='    cflags_cc = [ "-fexceptions" ]\n'; assert t in c
s=s[:a]+c.replace(t,'    if (is_wasm) {\n      cflags_cc = [ "-fwasm-exceptions" ]\n    } else {\n      cflags_cc = [ "-fexceptions" ]\n    }\n')+s[f:]
open(p,'w').write(s)
# O wasm não deixa um programa ler a própria pilha.
with open(v8+'/src/base/debug/stack_trace_emscripten.cc','a') as f:
  f.write("""
namespace partition_alloc::internal::base::debug {
size_t CollectStackTrace(const void** trace, size_t count) { return 0; }
}
""")
p=pa+'/partition_alloc/page_allocator_internals_posix.h'; s=open(p).read()
i=s.index('\nnamespace partition_alloc'); s=s[:i]+'\n#include "partition_alloc/paginas.h"\n'+s[i:]
open(p,'w').write(s)
# O leitor de metadados do Emscripten não conhece constantes decimais.
p=raiz+'/third_party/emsdk-nosso/upstream/emscripten/tools/webassembly.py'; s=open(p).read()
a='        case OpCode.REF_NULL:\n'; assert s.count(a)==1
s=s.replace(a,'        case OpCode.F32_CONST:\n          args.append(self.buf.read(4))\n        case OpCode.F64_CONST:\n          args.append(self.buf.read(8))\n'+a)
open(p,'w').write(s)
