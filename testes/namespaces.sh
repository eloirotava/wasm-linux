#!/bin/busybox sh
# O que um container precisa do kernel: PID, hostname e rede isolados, e duas
# redes isoladas conversando por uma bridge.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

falhou() { echo "FALHOU: $1"; exit 1; }
ok() { echo "ok: $1"; }

mountpoint -q /proc || mount -t proc proc /proc
mountpoint -q /dev || mount -t devtmpfs devtmpfs /dev
mountpoint -q /sys || mount -t sysfs sysfs /sys

pid=$(unshare --fork --pid --mount-proc sh -c 'echo $$')
[ "$pid" = 1 ] || falhou "primeiro processo tem PID $pid, não 1"
ok "namespace de PID"

antes=$(hostname)
dentro=$(unshare --uts sh -c 'hostname caixa1; hostname')
[ "$dentro" = caixa1 ] || falhou "hostname dentro: $dentro"
[ "$(hostname)" = "$antes" ] || falhou "hostname vazou para fora"
ok "namespace de UTS"

ip link add br0 type bridge
ip addr add 10.0.3.1/24 dev br0
ip link set br0 up

# Sem o par nomeado, o kernel chama a outra ponta de veth0; ela é movida logo
# para dentro do namespace, então o nome fica livre para a próxima.
ligar() {
  unshare --net sleep 300 &
  eval "pid$1=$!"
  alvo=$!
  tentativas=0
  while :; do
    ns=$(readlink "/proc/$alvo/ns/net") || falhou "processo da caixa $1 morreu"
    [ "$ns" = "$(readlink /proc/self/ns/net)" ] || break
    tentativas=$((tentativas + 1))
    [ "$tentativas" -lt 100 ] || falhou "namespace de rede $1 não apareceu"
    sleep 0.1
  done
  ip link add "caixa$1" type veth
  ip link set veth0 netns "$alvo"
  ip link set "caixa$1" master br0
  ip link set "caixa$1" up
  nsenter -t "$alvo" -n ip addr add "10.0.3.1$1/24" dev veth0
  nsenter -t "$alvo" -n ip link set veth0 up
}
ligar 1
ligar 2
ok "veth e bridge"

nsenter -t "$pid1" -n ping -c 1 -W 5 10.0.3.1 || falhou "caixa 1 não alcança a bridge"
nsenter -t "$pid1" -n ping -c 1 -W 5 10.0.3.12 || falhou "caixa 1 não alcança a caixa 2"
ok "rede entre containers"

kill "$pid1" "$pid2"
