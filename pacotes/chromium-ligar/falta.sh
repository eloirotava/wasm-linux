# As funções que o nosso Linux não tem, compiladas para entrar na ligação.
falta_em=$(cd "$(dirname "${BASH_SOURCE[0]}")/falta" && pwd)
mkdir -p /tmp/falta; rm -f /tmp/falta/*
for f in "$falta_em"/*; do
  case $f in
    *.c) "$CC" -O2 -w -matomics -mbulk-memory -c "$f" -o "/tmp/falta/$(basename "$f").o" ;;
    *.cc) "$CXX" -O2 -w -std=c++23 -matomics -mbulk-memory -c "$f" -o "/tmp/falta/$(basename "$f").o" ;;
  esac
done
export FALTA_OBJETOS=$(echo /tmp/falta/*.o)
