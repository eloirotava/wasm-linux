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
console.log("IDIOMA " + [/^\p{Lu}\p{L}+$/u.test("Óleo"), new Intl.NumberFormat("pt-BR").format(1234.5), new Date(0).toLocaleDateString("pt-BR", {timeZone: "UTC", dateStyle: "long"}), ["z", "é", "a"].sort(new Intl.Collator("pt").compare).join("")].join("|"));
console.log("PAGINA " + location.protocol + " altura=" + p.offsetHeight + " " + p.textContent);
fetch("dados.json").then((r) => r.json()).then((d) => console.log("FETCH " + d.ok), (e) => console.log("FETCH falhou " + e))
  .finally(() => console.log("FIM"));
</script>
H
cat >/tmp/www/peso.html <<'H'
<!doctype html><meta charset=utf-8><title>peso</title><style>div{will-change:transform;transform:rotate(1deg) scale(.99)}</style><body><script>
// Muito lixo do Blink enquanto a página é desenhada: pega objeto liberado em uso.
let n = 0, t0 = performance.now();
function quadro() {
  const raiz = document.createElement("section");
  for (let i = 0; i < 60; i++) { let p = raiz; for (let k = 0; k < 12; k++) { const d = document.createElement("div"); d.textContent = "x" + i * k; p.append(d); p = d; } }
  document.body.replaceChildren(raiz); raiz.getBoundingClientRect();
  if (n % 5 == 0 && window.gc) gc();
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
abre peso $P $SO --js-flags=--expose-gc http://127.0.0.1:8000/peso.html
# A janela, no mesmo servidor X que a página usa. O que ele desenha vai para um
# arquivo, e testes/foto.py monta a imagem fora da máquina.
echo "=== x11"
export DISPLAY=:0 XLOCALEDIR=/share/X11/locale
tar -xzf /x11.tar.gz -C /
mkdir -p /tmp/.X11-unix; mkfifo /tmp/entrada
Xvfb :0 -screen 0 1000x700x24 -ac -nolisten tcp -noreset -dumbSched </tmp/entrada >/tmp/tela 2>/tmp/xvfb.err &
exec 9>/tmp/entrada
for i in $(seq 50); do [ -S /tmp/.X11-unix/X0 ] && break; sleep 0.2; done
icewm >/tmp/icewm.err 2>&1 </dev/null &
sleep 2
$P --single-process --no-sandbox --no-zygote --disable-gpu --ozone-platform=x11 --enable-logging=stderr --data-path=/tmp/perfil-x \
  http://127.0.0.1:8000/pagina.html >/tmp/x11 2>&1 </dev/null & pid=$!
for i in $(seq 60); do grep -q 'CONSOLE.*"FIM"' /tmp/x11 && break; kill -0 $pid 2>/dev/null || break; sleep 1; done
echo "pronta em $i s"; sleep 4
# mouse em 500,450; aperta e solta o botão 1; depois a tecla A
printf '\001\000\364\001\302\001\000\000' >&9; sleep 1
printf '\002\001\364\001\302\001\000\000\003\001\364\001\302\001\000\000' >&9; sleep 2
printf '\004\046\000\000\000\000\000\000\005\046\000\000\000\000\000\000' >&9; sleep 3
kill -0 $pid 2>/dev/null && echo "x11: de pé"
head -c 7000 /tmp/x11; echo; echo "--- xvfb"; tail -5 /tmp/xvfb.err; echo "--- icewm"; tail -5 /tmp/icewm.err
ls -l /tmp/tela
echo "FOTO-INICIO"; head -c 60000000 /tmp/tela | gzip -1 | base64; echo "FOTO-FIM"
kill -9 $pid
free -m
for n in arquivo http; do grep -q 'PAGINA.*6x7=42' /tmp/$n || { echo "vm test guest failure: $n não abriu"; exit 1; }; done
q=$(sed -n 's/.*PESO \([0-9]*\) quadros.*/\1/p' /tmp/peso); [ "${q:-0}" -ge 20 ] || { echo "vm test guest failure: a página pesada parou (${q:-0} quadros)"; exit 1; }
grep -q 'IDIOMA true|1.234,5|1 de janeiro de 1970|aéz' /tmp/http || { echo "vm test guest failure: Intl ausente ou incompleto"; exit 1; }
for e in PAGINA click keydown; do grep -q "CONSOLE.*$e" /tmp/x11 || { echo "vm test guest failure: janela sem $e"; exit 1; }; done
echo "::vm-test::pass"
