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
for (const e of ["click", "keydown"]) addEventListener(e, (v) => { document.querySelector("h1").textContent = e + " ok"; console.log("EVENTO " + e + " " + (v.key || v.clientX)); });
console.log("PAGINA " + location.protocol + " altura=" + p.offsetHeight + " " + p.textContent);
fetch("dados.json").then((r) => r.json()).then((d) => console.log("FETCH " + d.ok), (e) => console.log("FETCH falhou " + e))
  .finally(() => console.log("FIM"));
</script>
H
cat >/tmp/www/peso.html <<'H'
<!doctype html><meta charset=utf-8><title>peso</title><style>div{will-change:transform;transform:rotate(1deg) scale(.99)}</style><body><script>
if (/plano/.test(location)) document.querySelector("style").remove();
// Muito lixo do Blink enquanto a página é desenhada: pega objeto liberado em uso.
let n = 0, t0 = performance.now();
function quadro() {
  const raiz = document.createElement("section");
  for (let i = 0; i < 60; i++) { let p = raiz; for (let k = 0; k < 12; k++) { const d = document.createElement("div"); d.textContent = "x" + i * k; p.append(d); p = d; } }
  document.body.replaceChildren(raiz); raiz.getBoundingClientRect();
  if (n % 5 == 0 && window.gc && !/nogc/.test(location)) gc();
  n++; if (n % 5 == 0) console.log("quadro " + n + ": " + Math.round(performance.now() - t0) + " ms");
  if (n < 80 && performance.now() - t0 < 60000) return requestAnimationFrame(quadro);
  console.log("PESO " + n + " quadros em " + Math.round(performance.now() - t0) + " ms"); console.log("FIM");
}
quadro();
</script>
H
echo '{"ok":"veio pela rede"}' >/tmp/www/dados.json
ip link set lo up 2>/dev/null || ifconfig lo 127.0.0.1 up
busybox httpd -p 127.0.0.1:8000 -h /tmp/www
P=/usr/lib/chromium/content_shell
ls -l /usr/lib/chromium; find /etc/fonts /usr/share/fonts | head -20
SO="--single-process --no-sandbox --no-zygote --disable-gpu --ozone-platform=headless --headless --enable-logging=stderr --data-path=/tmp/perfil"
# abre URL e espera a página dizer FIM
# Compara a página pesada com partes do coletor de lixo desligadas.
tenta() {
  nome=$1; pagina=$2; shift 2
  $P $SO "$@" http://127.0.0.1:8000/peso.html?$pagina >/tmp/r 2>&1 </dev/null & pid=$!
  for i in $(seq 25); do grep -q '"FIM"' /tmp/r && break; sleep 1; done
  echo "RESULTADO $nome | $i s | $(grep -oE '"(quadro|PESO)[^"]*"' /tmp/r | tail -1) | gcs $(grep -c ' ms: ' /tmp/r)"
  if ! grep -q '"FIM"' /tmp/r; then
    grep ' ms: ' /tmp/r | tail -2 | cut -c1-160
    for t in /proc/$pid/task/*; do echo "$(cat $t/comm) $(cut -d' ' -f3,14,15 $t/stat)"; done >/tmp/a; sleep 2
    for t in /proc/$pid/task/*; do echo "$(cat $t/comm) $(cut -d' ' -f3,14,15 $t/stat) $(cat $t/wchan 2>/dev/null)"; done >/tmp/b
    grep -E 'InProcRe|Composi|content_shell|Worker' /tmp/b; echo "-- mudaram"; cut -d' ' -f1-4 /tmp/b | diff /tmp/a - | grep '^>'
  fi
  kill -9 $pid; wait $pid; rm -rf /tmp/perfil
}
J=--js-flags=--expose-gc
tenta base x "$J --trace-gc"
tenta sem-gc-pedido nogc "$J --trace-gc"
tenta sem-camadas plano "$J --trace-gc"
tenta uma-thread x "$J --trace-gc --single-threaded-gc"
tenta sem-marcacao-paralela x "$J --trace-gc --no-cppheap-concurrent-marking"
tenta sem-marcacao-incremental x "$J --trace-gc --no-cppheap-concurrent-marking --no-cppheap-incremental-marking"
tenta sem-compactar x "$J --trace-gc --no-compact"
tenta memoria-folgada nogc "$J --trace-gc --initial-heap-size=1500"
echo "vm test guest success"; exit 0
