#!/usr/bin/env bash
# O Chromium como programa do nosso Linux em wasm. Fontes oficiais da versão cujo
# V8 é o mesmo do fork v8-wasm, com a pasta v8/ trocada pela do fork.
#   chromium.sh baixar
#   chromium.sh configurar | compilar   (dentro de `nix develop .#chromium-ambiente`)
set -euo pipefail
VERSAO=154.0.8037.57            # V8 15.4.80.11
V8=eabb669acc3abff6e2dda872b59855b1a9842c4d
EMSDK=7.0.5
base=$HOME/cr
aqui=$(cd "$(dirname "$0")" && pwd)
v8nosso=$aqui/../chromium-nativo
mkdir -p "$base"; cd "$base"
export PATH=$base/depot_tools:$PATH DEPOT_TOOLS_UPDATE=0
case $1 in
baixar)
  mkdir -p src
  curl -sfL "https://commondatastorage.googleapis.com/chromium-browser-official/chromium-$VERSAO-lite.tar.xz" |
    tar -xJ -C src --strip-components=1
  git clone -q --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git
  "$base/depot_tools/ensure_bootstrap"
  cd src
  # O motor
  rm -rf v8 && git init -q v8 && git -C v8 fetch -q --depth 1 https://github.com/BrowserPorts/v8-wasm.git "$V8"
  git -C v8 checkout -q FETCH_HEAD
  # As ferramentas do servidor, que o pacote de fontes não traz
  python3 tools/clang/scripts/update.py
  python3 tools/rust/update_rust.py
  gn=$(sed -n "s/.*'gn_version': '\(.*\)'.*/\1/p" DEPS)
  echo "gn/gn/linux-amd64 $gn" | cipd ensure -root buildtools/linux64 -ensure-file -
  mkdir -p third_party/cpython3/host/bin
  ln -sf "$(command -v python3)" third_party/cpython3/host/bin/python3
  # Pacotes que o DEPS busca no Google, pasta por pasta
  python3 - <<'P' > /tmp/gcs.txt
import re
s = open("DEPS").read()
for pasta in ("third_party/node/linux", "third_party/test_fonts/test_fonts"):
    d = re.search(r"'src/" + pasta + r"': \{.*?'bucket': '([^']+)'.*?'object_name': '([^']+)'", s, re.S)
    print(pasta, f"https://storage.googleapis.com/{d[1]}/{d[2]}")
P
  while read -r pasta url; do
    mkdir -p "$pasta"; curl -sfL "$url" | tar -xz -C "$pasta"
  done < /tmp/gcs.txt
  third_party/node/linux/node-linux-x64/bin/node --version
  mkdir -p third_party/dawn/tools/golang && ln -sfn "$(go env GOROOT)" third_party/dawn/tools/golang/linux-amd64
  git clone -q --depth 1 https://github.com/emscripten-core/emsdk.git third_party/emsdk-nosso
  (cd third_party/emsdk-nosso && ./emsdk install "$EMSDK" && ./emsdk activate "$EMSDK")
  pa=base/allocator/partition_allocator/src
  python3 -I "$v8nosso/emscripten.py" . v8 $pa
  cp "$v8nosso/paginas.h" $pa/partition_alloc/
  du -sh .; df -h /
  ;;
configurar)
  export AR=$(command -v "$AR") NM=$(command -v "$NM")
  cd src
  python3 -I "$v8nosso/maquina.py" . "$v8nosso" v8
  python3 -I "$aqui/adaptar.py" .
  # O Rust da máquina, com a biblioteca padrão dele
  mkdir -p "$base/rust/bin"
  printf '#!/bin/sh\ncase " $* " in *" --sysroot"*) exec %s/bin/rustc "$@" ;; esac\nexec %s/bin/rustc --sysroot %s "$@"\n' \
    "$RUST_COMPILADOR" "$RUST_COMPILADOR" "$RUST_SYSROOT" > "$base/rust/bin/rustc"
  chmod 755 "$base/rust/bin/rustc"; ln -sfn "$RUST_SYSROOT/lib" "$base/rust/lib"
  "$base/rust/bin/rustc" --version
  mkdir -p out/maquina
  { cat "$aqui/args.gn"
    echo "v8_wasm_host_node = \"$(ls -d "$PWD"/third_party/emsdk-nosso/node/*/bin/node)\""
    echo "rust_sysroot_absolute = \"$base/rust\""
    echo "rustc_version = \"$("$base/rust/bin/rustc" --version | tr -dc 'a-z0-9')\""
  } > out/maquina/args.gn
  buildtools/linux64/gn gen out/maquina --root-target=//content/shell:content_shell
  # O que o pacote enxuto não traz: lista tudo e deixa um arquivo vazio no lugar.
  while falta=$(ninja -C out/maquina -n content_shell 2>&1 | sed -n "s/^ninja: error: '\([^']*\)', needed by .* missing and no known rule.*/\1/p"); [ -n "$falta" ]; do
    echo "FALTA $falta"; mkdir -p "out/maquina/$(dirname "$falta")"; : > "out/maquina/$falta"
  done
  ninja -C out/maquina -n content_shell | tail -1
  ;;
compilar)
  cd src
  export MAQ_CC=$(command -v "$CC") MAQ_CXX_REAL=$(command -v "$CXX") MAQ_CXX="$v8nosso/ligacao.sh"
  # O que falta na musl, igual para esta ligação e para a rápida.
  . "$aqui/../chromium-ligar/falta.sh"
  # compilar tudo, ou compilar N: só a parte N dos arquivos, de 0 a 9. A 0 leva o
  # V8 inteiro; as outras dividem o resto pelo nome, para cada uma ter seu cache.
  touch /tmp/inicio
  # Antes do ninja: com o servidor cheio, ele pode não subir em tempo.
  for _ in 1 2 3 4 5; do sccache --start-server > /dev/null 2>&1 && break; sccache --show-stats > /dev/null 2>&1 && break; sleep 5; done
  if [ "$2" = tudo ]; then
    echo content_shell > /tmp/alvos
  else
    ninja -C out/maquina -t inputs content_shell | grep '\.o$' | python3 -c '
import sys, zlib
for o in sys.stdin.read().split():
    v8 = o.startswith(("obj/v8/", "wasm/", "gen/"))
    if o.startswith("clang_x64"):
        continue
    if (0 if v8 else 1 + zlib.crc32(o.encode()) % 9) == int(sys.argv[1]):
        print(o)' "$2" > /tmp/alvos
    wc -l < /tmp/alvos
  fi
  # Para antes do limite do servidor, para o cache ser guardado.
  erro=0; timeout -s INT "$(cat "$aqui/limite")" xargs -s 2000000 -a /tmp/alvos ninja -d keeprsp -C out/maquina -k 0 || erro=$?
  # Espera o sccache parar de gravar e deixa no cache só o que esta rodada usou.
  sccache --show-stats; sccache --stop-server > /dev/null || true
  for _ in $(seq 60); do pgrep -x sccache > /dev/null || break; sleep 2; done
  if [ "$2" = tudo ]; then  # os outros já guardaram a parte deles
    find "$SCCACHE_DIR" -type f > /tmp/depois
    sort -u /tmp/das-partes > /tmp/partes.ord
    comm -12 /tmp/partes.ord <(sort -u /tmp/depois) | xargs -r rm -f
  else
    find "$SCCACHE_DIR" -type f ! -newer /tmp/inicio -delete
  fi
  du -sh "$SCCACHE_DIR"
  if [ "$2" = tudo ]; then
    # Tudo o que a ligação lê, para religar.yml repetir só esse passo.
    cd out/maquina
    ninja -t commands content_shell | tail -1 > comando-de-ligar
    { echo comando-de-ligar; echo content_shell.rsp; find obj prebuilt_rustc_sysroot gen -name '*.o' -o -name '*.a' -o -name '*.rlib'
      find . -maxdepth 1 -name '*.pak' -o -maxdepth 1 -name '*.dat' -o -maxdepth 1 -name '*.bin'; ls -d test_fonts 2>/dev/null || true
    } > /tmp/pacote
    tar -cf - -T /tmp/pacote -C "$PWD/../.." build/toolchain/maquina build/toolchain/gcc_link_wrapper.py build/toolchain/wrapper_utils.py | zstd -T0 -6 -q -o /tmp/objetos.tar.zst
    # Para recompilar um arquivo só: os cabeçalhos gerados e os comandos.
    find gen -name '*.h' -o -name '*.inc' -o -name '*.ipp' -o -name '*.modulemap' > /tmp/cabecalhos
    ninja -t commands content_shell | grep -- ' -c ' | grep maquina/maq- > comandos-de-compilar
    { echo comandos-de-compilar; cat /tmp/cabecalhos; } | tar -cf - -T - | zstd -T0 -9 -q -o /tmp/cabecalhos.tar.zst
    ls -la /tmp/*.tar.zst; cd ../..
  fi
  exit $erro
  ;;
esac
