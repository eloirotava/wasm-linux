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
# Sem o gcc_link_wrapper.py do Chromium, que pede outros scripts da árvore.
sed -i 's#^.*gcc_link_wrapper.py[^-]*--output=[^ ]* -- ##' comando-de-ligar; cut -c1-120 comando-de-ligar
time bash -c "$(cat comando-de-ligar)" || { ls -la; exit 1; }
ls -la content_shell
# Conserta as chamadas de cauda que o LLVM gera erradas (ver binaryen.sh).
recursos=
for r in threads bulk-memory bulk-memory-opt mutable-globals sign-ext simd relaxed-simd multivalue \
  nontrapping-float-to-int reference-types exception-handling extended-const \
  call-indirect-overlong tail-call; do recursos="$recursos --enable-$r"; done
mv content_shell antes
time /tmp/binaryen/bin/wasm-opt --mvp-features $recursos -g --spill-pointers antes -o content_shell
chmod 755 content_shell; rm antes; ls -la content_shell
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
