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
echo "bindgen: $BINDGEN_WASM"

case $1 in
configurar)
  [ -d fonte ] || {
    mkdir fonte
    tar -xJf "$src" -C fonte --strip-components=1 \
      --exclude='*/testing/web-platform/tests' --exclude='*/js/src/tests' \
      --exclude='*/js/src/jit-test' --exclude='*/mobile/android'
    python3 -I "$aqui/../firefox-nativo/adaptar.py" fonte &&
      python3 -I "$aqui/navegador.py" fonte || exit 1
    patch -p1 -d fonte/third_party/rust/libc < "$REMENDOS_LIBC/libc-0.2.186-compat.patch"
    patch -p1 -d fonte/third_party/rust/libc < "$REMENDOS_LIBC/libc-wasm32-linux.patch"
    sed -i 's/"files":{[^}]*}/"files":{}/' fonte/third_party/rust/libc/.cargo-checksum.json
  }
  cd fonte && ./mach --no-interactive configure
  ;;
compilar)
  cd fonte && ./mach --no-interactive build --keep-going -v
  ;;
esac
