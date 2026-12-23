#!/usr/bin/env bash
# Prepara o firefox compilado para a máquina. Uso: converter.sh DIST/BIN SAIDA
# Toda chamada por ponteiro passa a ter um tipo só, como no GTK.
set -eu
recursos=
for r in threads bulk-memory bulk-memory-opt mutable-globals sign-ext simd multivalue \
  nontrapping-float-to-int reference-types exception-handling extended-const \
  call-indirect-overlong tail-call; do recursos="$recursos --enable-$r"; done
mkdir -p "$2"
medir=; [ ! -x /usr/bin/time ] || medir="/usr/bin/time -v"
$medir wasm-opt --mvp-features $recursos -g --fpcast-emu --pass-arg=max-func-params@24 \
  "$1/firefox" -o "$2/firefox.wasm"
ls -l "$1/firefox" "$2/firefox.wasm"
# O caminho da compilação vira barras, do mesmo tamanho e válido na máquina.
LC_ALL=C perl -0777 -i -pe 's{/nix/store/[0-9a-z]{32}-[-+._?=0-9A-Za-z]+}{"/" x length($&)}ge' "$2/firefox.wasm"
node -e 'console.time("validar"); new WebAssembly.Module(require("fs").readFileSync(process.argv[1])); console.timeEnd("validar")' "$2/firefox.wasm"
