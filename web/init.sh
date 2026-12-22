#!/bin/busybox sh
export PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root TERM=xterm-256color
hostname caixas
mkdir -p "$HOME"
cd "$HOME" || cd /
echo "$(uname -sr) $(uname -m)"
echo "apk add <pacote> instala; unshare cria namespaces."
exec setsid cttyhack sh
