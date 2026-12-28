# Passos que comparam o Firefox e o Chromium na mesma máquina. Imprime o JSON do tela.mjs.
import base64, json, pathlib
b = lambda t: base64.b64encode(t.encode()).decode()
pagina = pathlib.Path(__file__).with_name("comparar.html").read_text()
cgi = '#!/bin/sh\necho "$(cut -d" " -f1 /proc/uptime) $QUERY_STRING" >>/tmp/res\nprintf "Content-Type: text/plain\\r\\n\\r\\nok"\n'
mede = r'''#!/bin/sh
# mede NAVEGADOR RODADA
export HOME=/root DISPLAY=:0 DBUS_SESSION_BUS_ADDRESS=unix:path=/tmp/dbus-sessao
: >/tmp/res; sync; sleep 4; echo "MEMORIA $1 $2 antes $(date +%s)"
i=$(cut -d' ' -f1 /proc/uptime)
$1 http://127.0.0.1:8000/comparar.html >/tmp/$1.log 2>&1 & p=$!
for n in $(seq 110); do grep -q fim= /tmp/res && break; kill -0 $p || break; sleep 1; done
sleep 1; echo "MEMORIA $1 $2 durante $(date +%s)"
echo "MEDIDA $1 $2 abrir=$(grep -m1 pronto= /tmp/res | awk -v i=$i '{printf "%.1f", $1 - i}') $(cut -d' ' -f2 /tmp/res | tr '\n' ' ')"
grep -q fim= /tmp/res || tail -5 /tmp/$1.log
kill -9 $p; killall -9 firefox content_shell 2>/dev/null; sleep 1
'''
P = [["confere", "apk update && apk add xfce4 firefox chromium && echo instalado", "instalado"],
     ["roda", f"mkdir -p /tmp/w/cgi-bin; echo {b(cgi)} | base64 -d >/tmp/w/cgi-bin/r; echo {b(mede)} | base64 -d >/bin/mede; chmod 755 /tmp/w/cgi-bin/r /bin/mede; ip link set lo up; df -h / | tail -1"],
     ["roda", f"echo {b(pagina)} | base64 -d >/tmp/w/comparar.html; busybox httpd -p 127.0.0.1:8000 -h /tmp/w; wget -qO- '127.0.0.1:8000/cgi-bin/r?teste=1'; cat /tmp/res"],
     ["tela"], ["espera", 10000]]
for i, n in enumerate("firefox chromium chromium firefox firefox chromium".split()):
    P += [["roda", f"mede {n} {i + 1}"]] 
print(json.dumps(P, ensure_ascii=False))
