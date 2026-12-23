#!/bin/busybox sh
# Compila, liga e roda C e C++ dentro da máquina, medindo cada etapa.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
falha() { echo "vm test guest failure: $*"; exit 1; }
agora() { cut -d' ' -f1 /proc/uptime; }
etapa() {
  nome=$1; shift; antes=$(agora)
  "$@" || falha "$nome"
  echo "TEMPO $nome $(echo "$(agora) $antes" | awk '{printf "%.2f", $1 - $2}') s"
}
mkdir -p /proc && mount -t proc proc /proc
cd /tmp || falha cd
ls -lL /usr/bin/clang /usr/bin/wasm-ld; du -sh /usr
etapa versao-1 clang --version
etapa versao-2 clang --version
printf '#include <stdio.h>\nint main(void) { puts("oi do clang"); return 0; }\n' >oi.c
etapa c-1 clang -O2 oi.c -o oi
etapa c-2 clang -O2 oi.c -o oi
[ "$(./oi)" = "oi do clang" ] || falha "rodar C"
cat >oi.cc <<'SRC'
#include <iostream>
#include <stdexcept>
#include <vector>
int main() {
  try { std::vector<int>{}.at(1); } catch (const std::out_of_range &) { std::cout << "oi do clang++\n"; }
}
SRC
etapa c++ clang++ -O2 oi.cc -o oicc
[ "$(./oicc)" = "oi do clang++" ] || falha "rodar C++"
printf 'int resposta(void) { return 42; }\n' >a.c
printf 'int resposta(void);\nint main(void) { return resposta() != 42; }\n' >b.c
printf 'b: a.o b.o\n\tcc a.o b.o -o b\n%%.o: %%.c\n\tcc -O2 -c $< -o $@\n' >Makefile
etapa make-j2 make -j2
./b || falha "rodar o programa do make"
free -m
echo "::vm-test::pass"
