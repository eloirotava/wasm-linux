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
agora() { python3 -c "import time;print(int(time.time()*1000))"; }
t() { n=$1; shift; s=$(agora); "$@" >/dev/null; f=$(agora); echo "| nativo i386 | $n | $((f - s)) ms (inclui abrir um python) |"; }
t "abrir o python" python3 -c 'print(1)'
t "python inteiras" python3 -c 's=0
for i in range(1000000): s+=i%7'
t "python vírgula" python3 -c 's=0
for i in range(1000000): s+=i*0.5'
t "awk sem %" awk "BEGIN{for(i=0;i<1000000;i++)s+=i*0.5;print s}"
t "awk com %" awk "BEGIN{for(i=0;i<1000000;i++)s+=i%7;print s}"
t x87 ./x87
t sse2 ./sse2
