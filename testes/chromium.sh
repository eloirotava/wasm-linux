#!/bin/busybox sh
# O content_shell do Chromium, sem janela e num processo só, dentro da máquina.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin HOME=/tmp/casa LC_ALL=C.UTF-8
mkdir -p /proc /tmp /sys && mount -t proc proc /proc && mount -t tmpfs tmpfs /tmp
sh /vm-test-setup-dev-fd 2>/dev/null
mkdir -p $HOME /dev/shm; mount -t tmpfs tmpfs /dev/shm
cat >/tmp/pagina.html <<'H'
<!doctype html><meta charset=utf-8><title>oi</title>
<body style="font:28px sans-serif;background:linear-gradient(120deg,#0b3,#06c);color:#fff;padding:40px">
<h1>Chromium nativo em wasm</h1><p id=p>sem JavaScript</p>
<script>p.textContent = navigator.userAgent + " | 6x7=" + 6 * 7;
console.log("PAGINA " + p.textContent)</script>
H
ip link set lo up 2>/dev/null || ifconfig lo 127.0.0.1 up
export FONTCONFIG_FILE=$(find /etc/fonts /usr -name fonts.conf 2>/dev/null | head -1); echo "fontes: $FONTCONFIG_FILE"
P=/usr/lib/chromium/content_shell
ls -l /usr/lib/chromium
degrau() {
  nome=$1; limite=$2; shift 2
  echo "=== $nome"; antes=$(cut -d. -f1 /proc/uptime)
  timeout $limite "$@"; fim=$?
  echo "=== $nome: saiu com $fim em $(($(cut -d. -f1 /proc/uptime) - antes)) s"
  return $fim
}
SO="--single-process --no-sandbox --no-zygote --disable-gpu --ozone-platform=headless --headless --enable-logging=stderr --data-path=/tmp/perfil"
# Aos 80 s, se ainda estiver vivo: o que cada thread está fazendo.
retrato() {
  sleep 80
  for p in $(pidof content_shell); do
    for t in /proc/$p/task/*; do
      echo "THREAD $1 $(cat $t/comm) $(sed -n 's/^State:[[:space:]]*//p' $t/status) wchan=$(cat $t/wchan 2>/dev/null) $(cut -d' ' -f14,15 $t/stat)"
    done
  done
}
tenta() {
  nome=$1; shift
  retrato $nome &
  degrau $nome 100 "$@" >/tmp/$nome 2>&1 </dev/null
  head -c 5000 /tmp/$nome; echo; echo "... fim de $nome:"; tail -c 2500 /tmp/$nome
}
tenta janela $P $SO file:///tmp/pagina.html
tenta janela_v1 $P $SO --v=1 file:///tmp/pagina.html
tenta texto $P $SO --run-web-tests file:///tmp/pagina.html
free -m
grep -q 'PAGINA.*6x7=42' /tmp/janela /tmp/janela_v1 || { echo "vm test guest failure: a página não apareceu"; exit 1; }
echo "::vm-test::pass"
