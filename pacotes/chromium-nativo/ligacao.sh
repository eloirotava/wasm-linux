#!/bin/sh
# Fica entre a ponte e o compilador e só mexe na ligação. É separado de ponte.py
# porque o cache inteiro depende do conteúdo dela: mudar lá recompila tudo.
for a; do case $a in -c|-E|-S) exec "$MAQ_CXX_REAL" "$@" ;; esac; done
n=$#
while [ "$n" -gt 0 ]; do
  a=$1; shift; n=$((n - 1))
  case $a in -luuid) ;; *) set -- "$@" "$a" ;; esac
done
# Os nossos vêm primeiro: quando o Chromium define a mesma função, vale a nossa.
exec "$MAQ_CXX_REAL" $FALTA_OBJETOS "$@" $X11_LIGAR -Wl,--allow-multiple-definition $LIGAR_MAIS
