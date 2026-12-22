#!/bin/sh
# Dentro de um alpine i386: pacotes do python e o mesmo C com x87 e SSE2.
set -e
apk add -q gcc musl-dev xorriso python3
mkdir /x; cd /x
apk fetch -q -R python3
gcc -O2 -static -march=i686 -mfpmath=387 /medir/conta.c -o x87
gcc -O2 -static -march=pentium4 -msse2 -mfpmath=sse /medir/conta.c -o sse2
grep -h . /etc/alpine-release; gcc -dumpmachine; gcc -Q --help=target | grep -E -- '-march=|-mfpmath=|-msse2 '
xorriso -as mkisofs -quiet -R -o /saida/extra.iso /x
t() { n=$1; shift; s=$(date +%s%N); "$@" >/dev/null; f=$(date +%s%N); echo "| nativo i386 | $n | $(( (f - s) / 1000000 )) ms |"; }
t "abrir o python" python3 -c 'print(1)'
t "python inteiras" python3 -c 's=0
for i in range(1000000): s+=i%7'
t "python vírgula" python3 -c 's=0
for i in range(1000000): s+=i*0.5'
t x87 ./x87
t sse2 ./sse2
