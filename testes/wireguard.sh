#!/bin/busybox sh
# Dois containers ligados por veth, com um túnel WireGuard por cima.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

falhou() { echo "FALHOU: $1"; exit 1; }
ok() { echo "ok: $1"; }

mountpoint -q /proc || mount -t proc proc /proc
mountpoint -q /dev || mount -t devtmpfs devtmpfs /dev
mountpoint -q /sys || mount -t sysfs sysfs /sys
cd /tmp
umask 077

ip link add wg0 type wireguard || falhou "o kernel não cria interface wireguard"
ok "interface wireguard"

unshare --net sleep 300 &
outro=$!
while [ "$(readlink /proc/$outro/ns/net)" = "$(readlink /proc/self/ns/net)" ]; do sleep 0.1; done
la() { nsenter -t "$outro" -n "$@"; }

ip link add fio0 type veth
ip link set veth0 netns "$outro"
ip addr add 10.1.0.1/24 dev fio0
ip link set fio0 up
la ip addr add 10.1.0.2/24 dev veth0
la ip link set veth0 up

wg genkey > a; wg pubkey < a > a.pub
wg genkey > b; wg pubkey < b > b.pub
la ip link add wg0 type wireguard
wg set wg0 listen-port 51820 private-key a peer "$(cat b.pub)" \
  allowed-ips 10.2.0.2/32 endpoint 10.1.0.2:51820
la wg set wg0 listen-port 51820 private-key b peer "$(cat a.pub)" allowed-ips 10.2.0.1/32
ip addr add 10.2.0.1/24 dev wg0
la ip addr add 10.2.0.2/24 dev wg0
ip link set wg0 up
la ip link set wg0 up

ping -c 3 -W 5 10.2.0.2 || { wg show; falhou "o túnel não responde"; }
[ "$(wg show wg0 latest-handshakes | cut -f2)" -gt 0 ] || falhou "sem handshake"
ok "ping pelo túnel"

# 8 MB pelo túnel, conferidos na chegada.
dd if=/dev/urandom of=dados bs=1M count=8 2>/dev/null
la nc -l -p 5000 < /dev/null > chegou &
receptor=$!
sleep 1
inicio=$(date +%s)
nc -w 20 10.2.0.2 5000 < dados
wait "$receptor" || true
[ "$(sha256sum < dados)" = "$(sha256sum < chegou)" ] || { ls -l dados chegou; falhou "dados corrompidos"; }
ok "8 MB pelo túnel em $(($(date +%s) - inicio)) s"
wg show wg0 transfer
kill "$outro"
