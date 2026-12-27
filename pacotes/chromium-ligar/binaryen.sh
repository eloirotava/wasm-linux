#!/usr/bin/env bash
# Um wasm-opt que conserta chamadas de cauda erradas do LLVM.   uso: binaryen.sh PASTA
# Ao passar um struct por valor numa chamada de cauda, o LLVM guarda a cópia no quadro
# da função que chama, devolve esse quadro e só então salta: a função chamada escreve
# por cima do próprio argumento. O passo fica no lugar do --spill-pointers e faz de
# toda chamada de cauda com quadro uma chamada comum, com o quadro ainda reservado.
# As Builtins_* do V8 dependem das chamadas de cauda e ficam como estão.
set -euo pipefail
[ ! -x "$1/bin/wasm-opt" ] || exit 0
f=$(mktemp -d); cd "$f"
git clone -q --depth 1 --branch version_134.a https://github.com/WebAssembly/binaryen.git .
cat > src/passes/SpillPointers.cpp <<'P'
#include <atomic>
#include <cstdio>
#include "ir/find_all.h"
#include "pass.h"
#include "wasm-builder.h"
#include "wasm.h"

namespace wasm {
static struct Conta {
  std::atomic<int> funcoes{0}, chamadas{0}, puladas{0};
  ~Conta() {
    if (funcoes) fprintf(stderr, "caudas: %d chamadas em %d funcoes, %d puladas\n", chamadas.load(), funcoes.load(), puladas.load());
  }
} conta;

struct SpillPointers : public WalkerPass<PostWalker<SpillPointers>> {
  bool isFunctionParallel() override { return true; }
  bool addsEffects() override { return true; }
  std::unique_ptr<Pass> create() override { return std::make_unique<SpillPointers>(); }

  Name sp;
  int32_t quadro = 0;
  int trocas = 0;

  void doWalkFunction(Function* func) {
    if (func->name.startsWith("Builtins_")) return;
    sp = getModule()->globals[0]->name; // o ponteiro da pilha é sempre o primeiro
    quadro = 0;
    trocas = 0;
    for (auto* b : FindAll<Binary>(func->body).list) {
      auto* g = b->left->dynCast<GlobalGet>();
      auto* c = b->right->dynCast<Const>();
      if (b->op == SubInt32 && g && c && g->name == sp) quadro = std::max(quadro, c->value.geti32());
    }
    if (!quadro) return;
    PostWalker<SpillPointers>::doWalkFunction(func);
    if (trocas) { conta.funcoes++; conta.chamadas += trocas; }
  }

  template<typename T> void troca(T* c, Expression** alvo, Type resultado) {
    if (!c->isReturn) return;
    for (auto* o : c->operands) if (o->type == Type::unreachable) { conta.puladas++; return; }
    if (alvo && (*alvo)->type == Type::unreachable) { conta.puladas++; return; }
    Builder b(*getModule());
    auto* f = getFunction();
    auto* bloco = b.makeBlock();
    auto guarda = [&](Expression*& o) {
      auto t = o->type;
      auto v = b.addVar(f, t);
      bloco->list.push_back(b.makeLocalSet(v, o));
      o = b.makeLocalGet(v, t);
    };
    for (auto*& o : c->operands) guarda(o);
    if (alvo) guarda(*alvo);
    auto move = [&](BinaryOp op) {
      bloco->list.push_back(b.makeGlobalSet(sp, b.makeBinary(op, b.makeGlobalGet(sp, Type::i32), b.makeConst(quadro))));
    };
    move(SubInt32);
    c->isReturn = false;
    c->type = resultado;
    if (resultado == Type::none) {
      bloco->list.push_back(c);
      move(AddInt32);
      bloco->list.push_back(b.makeReturn());
    } else {
      auto v = b.addVar(f, resultado);
      bloco->list.push_back(b.makeLocalSet(v, c));
      move(AddInt32);
      bloco->list.push_back(b.makeReturn(b.makeLocalGet(v, resultado)));
    }
    bloco->finalize();
    trocas++;
    replaceCurrent(bloco);
  }
  void visitCall(Call* c) { troca(c, nullptr, getModule()->getFunction(c->target)->getResults()); }
  void visitCallIndirect(CallIndirect* c) { troca(c, &c->target, c->heapType.getSignature().results); }
};

Pass* createSpillPointersPass() { return new SpillPointers(); }
} // namespace wasm
P
cmake -S . -B b -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DBUILD_STATIC_LIB=ON > /dev/null
cmake --build b -j "$(nproc)" --target wasm-opt > b.log 2>&1 || { grep -A8 'error' b.log | head -60; exit 1; }
cat > t.wat <<'W'
(module (memory 1) (global $sp (mut i32) (i32.const 1024))
 (func $le (param $p i32) (result i32) (local $q i32)
  (global.set $sp (local.tee $q (i32.sub (global.get $sp) (i32.const 32))))
  (i32.store (local.get $q) (i32.const 1)) (i32.store offset=16 (local.get $q) (i32.const 1))
  (global.set $sp (i32.add (local.get $q) (i32.const 32)))
  (i32.load (local.get $p)))
 (func (export "f") (result i32) (local $q i32)
  (global.set $sp (local.tee $q (i32.sub (global.get $sp) (i32.const 16))))
  (i32.store (local.get $q) (i32.const 42))
  (global.set $sp (i32.add (local.get $q) (i32.const 16)))
  (return_call $le (local.get $q)))
 (func (export "sp") (result i32) (global.get $sp)))
W
export LD_LIBRARY_PATH=$PWD/b/lib
b/bin/wasm-opt --enable-tail-call t.wat -o antes.wasm
b/bin/wasm-opt --enable-tail-call --spill-pointers t.wat -o depois.wasm
node -e 'const r=n=>{const e=new WebAssembly.Instance(new WebAssembly.Module(require("fs").readFileSync(n+".wasm"))).exports;return e.f()+" "+e.sp()};console.log("antes",r("antes"),"depois",r("depois"));if(r("antes")!="1 1024"||r("depois")!="42 1024")process.exit(1)'
install -Dm755 b/bin/wasm-opt "$1/bin/wasm-opt.bin"
mkdir -p "$1/lib"; find b -name 'libbinaryen.so*' -exec cp -P {} "$1/lib/" \;
printf '#!/bin/sh\nd=$(dirname "$(readlink -f "$0")")\nLD_LIBRARY_PATH=$d/../lib exec "$d/wasm-opt.bin" "$@"\n' > "$1/bin/wasm-opt"
chmod 755 "$1/bin/wasm-opt"
