#!/usr/bin/env bash
# Repete só a ligação do content_shell, com os objetos de uma rodada anterior.
# uso: ligar.sh OBJETOS.tar.zst
set -euo pipefail
aqui=$(cd "$(dirname "$0")" && pwd); src=$HOME/cr/src
mkdir -p "$src/out/maquina" "$src/third_party/cpython3/host/bin"
cd "$src/out/maquina"
zstd -dc "$1" | tar -x
rm -rf "$src/build"; mv build "$src/build"
ln -sfn "$(command -v python3)" "$src/third_party/cpython3/host/bin/python3"
export AR=$(command -v "$AR") MAQ_CC=$(command -v "$CC") MAQ_CXX_REAL=$(command -v "$CXX") MAQ_CXX="$aqui/../chromium-nativo/ligacao.sh"
. "$aqui/falta.sh"
# PROVISÓRIO, até uma completa com o conserto do ICU: os dados de idioma inteiros.
icu=$(find obj/third_party/icu -name '*icudtl_dat*.o'); echo "ICU: $icu"
if [ -n "$icu" ] && [ "$(stat -c %s "$icu")" -lt 5000000 ]; then
  curl -sfL "https://chromium.googlesource.com/chromium/deps/icu.git/+/6ebb40c594776cc2c21ea14df85a2a89a328b364/common/icudtl.dat?format=TEXT" | base64 -d > /tmp/icudtl.dat
  nome=$("${NM:-nm}" "$icu" | sed -n 's/.* \(icudt[0-9]*_dat\)$/\1/p' | head -1); echo "símbolo: $nome"; ls -l /tmp/icudtl.dat
  printf '__attribute__((aligned(16))) const unsigned char %s[] = {\n#embed "/tmp/icudtl.dat"\n};\n' "$nome" > /tmp/icu.c
  "$CC" -std=c23 -O2 -w -matomics -mbulk-memory -c /tmp/icu.c -o "$icu"; ls -l "$icu"
fi
# Sem o gcc_link_wrapper.py do Chromium, que pede outros scripts da árvore.
sed -i 's#^.*gcc_link_wrapper.py[^-]*--output=[^ ]* -- ##' comando-de-ligar; cut -c1-120 comando-de-ligar
time bash -c "$(cat comando-de-ligar)" || { ls -la; exit 1; }
ls -la content_shell
# O coletor de lixo do Blink procura ponteiros na pilha, mas em wasm as variáveis
# locais não ficam lá: objetos em uso eram liberados. Isto copia cada ponteiro para
# a pilha antes das chamadas. A 134 é a primeira a cobrir a pilha de operandos.
bin=/tmp/binaryen; mkdir -p $bin
curl -sfL https://github.com/WebAssembly/binaryen/releases/download/version_134.a/binaryen-version_134.a-x86_64-linux.tar.gz | tar -xz -C $bin --strip-components=1
recursos=
for r in threads bulk-memory bulk-memory-opt mutable-globals sign-ext simd relaxed-simd multivalue \
  nontrapping-float-to-int reference-types exception-handling extended-const \
  call-indirect-overlong tail-call; do recursos="$recursos --enable-$r"; done
mv content_shell sem_ponteiros
time $bin/bin/wasm-opt --mvp-features $recursos -g --spill-pointers --simplify-locals-nostructure --vacuum --reorder-locals \
  sem_ponteiros -o content_shell
chmod 755 content_shell; rm sem_ponteiros
ls -la content_shell
python3 - <<'P'
d = open("content_shell", "rb").read(); i = 8
def leb(i):
    r = s = 0
    while True:
        b = d[i]; i += 1; r |= (b & 127) << s; s += 7
        if b < 128: return r, i
while i < len(d):
    t = d[i]; n, j = leb(i + 1)
    if t == 11:
        c, k = leb(j)
        for x in range(c):
            f, k = leb(k)
            assert f == 1; n2, k = leb(k); print("dados", x, n2); k += n2
    i = j + n
P
