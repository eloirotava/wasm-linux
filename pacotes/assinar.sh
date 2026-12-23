#!/bin/sh
# Assina o índice de pacotes de uma página já montada.
# uso: assinar.sh PASTA_DO_SITE CHAVE.pem [apk]   (cria a chave se não existir)
# A máquina só aceita pacotes de quem tem essa chave: guarde-a fora do site.
set -eu
site=$1 chave=$2 apk=${3:-apk}
[ -f "$chave" ] || (umask 077 && openssl genrsa -out "$chave" 4096)
"$apk" --allow-untrusted adbsign --reset-signatures --sign-key "$chave" "$site/apk/wasm32/Packages.adb"
openssl rsa -in "$chave" -pubout -out "$site/apk/chave.rsa.pub" 2>/dev/null
