#!/bin/busybox sh
# O Firefox inteiro, sem janela, dentro da máquina.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin HOME=/tmp/casa
export MOZ_LOG=SharedMemory:3 MOZ_HEADLESS=1 MOZ_CRASHREPORTER_DISABLE=1 LC_ALL=C.UTF-8
mkdir -p /proc /tmp && mount -t proc proc /proc && mount -t tmpfs tmpfs /tmp
sh /vm-test-setup-dev-fd 2>/dev/null
mkdir -p $HOME /tmp/perfil
cat >/tmp/perfil/user.js <<'JS'
user_pref("browser.dom.window.dump.enabled", true);
user_pref("devtools.console.stdout.chrome", true);
user_pref("browser.region.network.url", "");
JS
cat >/tmp/pagina.html <<'H'
<!doctype html><meta charset=utf-8><title>oi</title>
<body style="font:28px sans-serif;background:linear-gradient(120deg,#0b3,#06c);color:#fff;padding:40px">
<h1>Firefox nativo em wasm</h1><p id=p>sem JavaScript</p>
<script>p.textContent = navigator.userAgent + " | 6x7=" + 6 * 7</script>
H
degrau() {
  nome=$1; limite=$2; shift 2
  echo "=== $nome"; antes=$(cut -d. -f1 /proc/uptime)
  timeout $limite "$@"; fim=$?
  echo "=== $nome: saiu com $fim em $(($(cut -d. -f1 /proc/uptime) - antes)) s"
  return $fim
}
ls -l /bin/firefox /usr/lib/firefox/firefox
degrau versao 60 firefox --version || exit 1
degrau foto 400 firefox --profile /tmp/perfil --screenshot /tmp/foto.png --window-size 800,500 file:///tmp/pagina.html
free -m
[ -s /tmp/foto.png ] || { echo "sem foto"; exit 1; }
echo "FOTO-INICIO"; base64 /tmp/foto.png; echo "FOTO-FIM"
