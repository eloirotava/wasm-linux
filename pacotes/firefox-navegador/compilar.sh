#!/usr/bin/env bash
# Compila o Firefox em ~/ff, dentro de `nix develop .#firefox-ambiente`.
#   compilar.sh configurar | compilar
set -u
aqui=$(cd "$(dirname "$0")" && pwd)
mkdir -p ~/ff && cd ~/ff
export HOME=$PWD MOZBUILD_STATE_PATH=$PWD/mozbuild TMPDIR=/tmp
export AR=llvm-ar RANLIB=llvm-ranlib NM=llvm-nm
unset CONFIG_SITE
# O que o clang embrulhado pelo Nix acrescenta, para o bindgen, que não passa por ele.
BINDGEN_WASM=$(echo | $CXX -x c++ -E -v - 2>&1 | sed -n '/search starts here/,/End of search/{/^ /{s/^ /-isystem/;p}}' | tr '\n' ' ')
export BINDGEN_WASM="-nostdinc $BINDGEN_WASM"
# O mesmo para os caixotes que chamam o bindgen por conta própria.
export BINDGEN_EXTRA_CLANG_ARGS_wasm32_unknown_linux_musl="--target=wasm32-unknown-linux-musl -fvisibility=default $BINDGEN_WASM"

case $1 in
configurar)
  [ -d fonte ] || {
    mkdir fonte
    tar -xJf "$src" -C fonte --strip-components=1 \
      --exclude='*/testing/web-platform/tests'
    python3 -I "$aqui/../firefox-nativo/adaptar.py" fonte &&
      python3 -I "$aqui/navegador.py" fonte || exit 1
    patch -p1 -d fonte/third_party/rust/libc < "$REMENDOS_LIBC/libc-0.2.186-compat.patch"
    patch -p1 -d fonte/third_party/rust/libc < "$REMENDOS_LIBC/libc-wasm32-linux.patch"
    sed -i 's/"files":{[^}]*}/"files":{}/' fonte/third_party/rust/libc/.cargo-checksum.json
    cp "$MMAP_ZINHO" fonte/libmmapzinho.a
    # As cópias do GTK de bibliotecas que o Firefox também traz.
    todas=() donas=()
    for d in ${PKG_CONFIG_PATH//:/ }; do
      [ "$(basename "$(dirname "$d")")" = lib ] || continue
      for a in "$(dirname "$d")"/*.a; do
        [ -f "$a" ] || continue
        todas+=("$a")
        case ${a##*/} in libcairo.a | libpixman-1.a | libpng16.a | libexpat.a | libharfbuzz.a | libfribidi.a | libz.a) donas+=("$a") ;; esac
      done
    done
    python3 "$aqui/isolar.py" fonte/bib-gtk fonte/gfx/cairo/cairo/src/cairo-rename.h --donas "${donas[@]}" --todas "${todas[@]}" || exit 1
    for a in fonte/bib-gtk/*.a; do llvm-ranlib "$a" && llvm-nm "$a" > /dev/null || exit 1; done
    llvm-nm fonte/bib-gtk/libcairo.a | grep ' [TU] ' | awk '{print $NF}' | sort -u | head -5
    # Onde o código ainda trata wasm32 de um jeito próprio, para consulta.
    grep -rnE 'target_arch = "wasm32"|target_family = "wasm"' fonte --include=*.rs --include=Cargo.toml > /tmp/wasm32.txt
  }
  cd fonte && ./mach --no-interactive configure
  ;;
compilar)
  # Vigia: anota o estado do servidor e derruba a compilação que emudecer.
  (while sleep 300; do
    { date; free -m | sed -n 2,3p; ps -eo etimes,pcpu,rss,args --sort=-rss | head -8 | cut -c1-160; } >> /tmp/vigia.log
    [ $(($(date +%s) - $(stat -c %Y /tmp/compilar.log))) -lt 2400 ] || { echo "40 min sem saída" >> /tmp/vigia.log; pkill -x gmake; pkill -x cargo; }
  done) &
  vigia=$!
  cd fonte && ./mach --no-interactive build --keep-going -v
  fim=$?
  kill $vigia
  [ $fim != 0 ] || tar -chf - -C ../obj/dist bin | zstd -T0 -6 > /tmp/dist-bin.tar.zst
  sccache --show-stats > /tmp/sccache.log
  exit $fim
  ;;
esac
