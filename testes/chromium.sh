#!/bin/busybox sh
# O content_shell do Chromium, sem janela e num processo só, dentro da máquina.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin HOME=/tmp/casa LC_ALL=C.UTF-8
mkdir -p /proc /tmp /sys && mount -t proc proc /proc && mount -t tmpfs tmpfs /tmp
sh /vm-test-setup-dev-fd 2>/dev/null
mkdir -p $HOME /dev/shm; mount -t tmpfs tmpfs /dev/shm
mkdir -p /tmp/www; cat >/tmp/www/pagina.html <<'H'
<!doctype html><meta charset=utf-8><title>oi</title>
<body style="font:28px sans-serif;margin:0;height:600px;background:linear-gradient(120deg,#0b3,#06c);color:#fff">
<div style="padding:40px"><h1>Chromium nativo em wasm</h1><p id=p>sem JavaScript</p>
<canvas id=c width=300 height=120 style="background:#fff3;border-radius:16px"></canvas></div>
<script>
p.textContent = navigator.userAgent + " | 6x7=" + 6 * 7;
const g = c.getContext("2d"); g.fillStyle = "#fd0";
for (let i = 0; i < 9; i++) g.fillRect(10 + i * 32, 110 - i * 11, 24, i * 11 + 4);
console.log("PAGINA " + location.protocol + " altura=" + p.offsetHeight + " " + p.textContent);
fetch("dados.json").then((r) => r.json()).then((d) => console.log("FETCH " + d.ok), (e) => console.log("FETCH falhou " + e))
  .finally(() => console.log("FIM"));
</script>
H
echo '{"ok":"veio pela rede"}' >/tmp/www/dados.json
ip link set lo up 2>/dev/null || ifconfig lo 127.0.0.1 up
busybox httpd -p 127.0.0.1:8000 -h /tmp/www
P=/usr/lib/chromium/content_shell
ls -l /usr/lib/chromium; find /etc/fonts /usr/share/fonts | head -20
SO="--single-process --no-sandbox --no-zygote --disable-gpu --ozone-platform=headless --headless --enable-logging=stderr --data-path=/tmp/perfil"
# abre URL e espera a página dizer FIM
abre() {
  nome=$1; shift; antes=$(cut -d. -f1 /proc/uptime)
  "$@" >/tmp/$nome 2>&1 </dev/null & pid=$!
  for i in $(seq 90); do
    grep -q 'CONSOLE.*"FIM"' /tmp/$nome && break
    kill -0 $pid 2>/dev/null || break
    sleep 1
  done
  echo "=== $nome: $(($(cut -d. -f1 /proc/uptime) - antes)) s"
  kill $pid 2>/dev/null; sleep 1; kill -9 $pid 2>/dev/null; wait $pid
  head -c 6000 /tmp/$nome; echo
}
echo "=== janela"
abre arquivo $P $SO file:///tmp/www/pagina.html
abre http $P $SO http://127.0.0.1:8000/pagina.html
# A foto sai pelo modo de teste, que usa fontes ao lado do programa.
D=/usr/lib/chromium; mkdir -p $D/etc/fonts $D/test_fonts; cp /usr/share/fonts/* $D/test_fonts/
cat >$D/etc/fonts/fonts.conf <<'C'
<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig><dir>/test_fonts</dir><dir>/usr/lib/chromium/test_fonts</dir><cachedir>/tmp/fc</cachedir></fontconfig>
C
echo "=== foto"
timeout 120 $P $SO --run-web-tests "http://127.0.0.1:8000/pagina.html'0" >/tmp/foto.txt 2>/tmp/foto.err </dev/null; echo "saiu com $?"
head -c 1500 /tmp/foto.err; grep -a '^Content\|^CONSOLE\|^#\|Layout' /tmp/foto.txt | head -40
echo "FOTO-INICIO"; base64 /tmp/foto.txt; echo "FOTO-FIM"
free -m
for n in arquivo http; do grep -q 'PAGINA.*6x7=42' /tmp/$n || { echo "vm test guest failure: $n não abriu"; exit 1; }; done
echo "::vm-test::pass"
