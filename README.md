# wasm-linux

Containers no estilo LXC dentro de um kernel Linux compilado para WebAssembly.
Não há emulação de CPU: o kernel é um módulo wasm e cada processo também.

O kernel é o Linux 7.4 com o porte para wasm do
[tombl/linux](https://github.com/tombl/linux) (feito para o 7.1.5), levado ao 7.4 em
`pacotes/linux/`: totalmente desnecessário e igual a todos os anteriores. A base (musl,
BusyBox, `apk` e pacotes para wasm32) é a
[Lowland](https://github.com/tombl/distro). Este repositório acrescenta a
configuração de rede para containers (veth, bridge, nf_tables), uma imagem
mínima, os testes e a página.

A imagem segue a receita do Alpine (musl + BusyBox + apk), mas não é o Alpine:
ele não publica binários para wasm, e os pacotes vêm do repositório da Lowland.

## Etapas

- [x] 1. Shell no navegador, com namespaces, veth e bridge no kernel
- [ ] 2. Comando `caixa`: criar, entrar, parar, remover
- [ ] 3. Internet nos containers: NAT no kernel (o relay por
      WebSocket já atende a máquina principal)
- [x] 4. Disco persistente no navegador (OPFS)
- [x] 5. Área de trabalho: servidor X, IceWM e terminal

## Usar

Baixe o artefato `site` da última execução em Actions e rode:

    npm install
    node servir.js site 8080

Abra `http://127.0.0.1:8080/`. É preciso Chrome ou Edge 137+, Firefox 131+ ou
Safari 18.4+. `?cpus=2` limita os processadores da máquina.

O disco (ext4, 1 GB) fica no navegador e sobrevive a recarregar a página; os
programas abertos, não. Fechar a aba equivale a puxar a tomada: pode se perder
o último segundo de escrita. Ele vale para aquele navegador e aquele endereço, e
some se os dados do site forem apagados; os botões do topo baixam e restauram
uma cópia. Uma segunda aba, ou `?temporario`, usa um disco descartável. O
kernel vem sempre da página; os programas instalados ficam no disco e se
atualizam com `apk upgrade`.

`pacotes/` tem os programas portados aqui. O htop e o `wg` já vêm na imagem; o
[cloudflared-rs](https://github.com/eloirotava/cloudflared-rs) se instala com
`apk add cloudflared-rs`. O WireGuard está ligado no kernel.

O botão "Área de trabalho" liga um IceWM. Na primeira vez a página instala no
disco o pacote gráfico (12 MB). Não há placa de vídeo no kernel: o Xvfb leva um
driver pequeno (`pacotes/x11/pagina.c`) que manda por stdout os retângulos
alterados e recebe mouse e teclado por stdin; `web/tela.js` desenha num canvas.
O teclado é o brasileiro (ABNT2). Como wasm não tem `fork()`, o servidor, o
IceWM e o st abrem programas com `posix_spawn()`. O tamanho da tela é o da janela
do navegador na hora de ligar.

`apk add mousepad` instala o editor de texto do Xfce, com o GTK 3 inteiro num
programa só (`pacotes/gtk/`). O GTK chama funções por ponteiros de outro tipo, o
que em wasm derruba o programa; o `wasm-opt --fpcast-emu` do Binaryen reescreve
essas chamadas, e `web/lowland-ponteiros.patch` ensina a página a chamar programas
convertidos. Com isso a libffi cabe em 80 linhas de C (`pacotes/gtk/ffi/`). Ficam
de fora impressão, acessibilidade e traduções.

`apk add xfce4` troca o IceWM pelo Xfce 4.20 (`pacotes/xfce/`): xfwm4, painel,
xfdesktop, xfconf e o D-Bus. O painel carregaria os plugins com `dlopen()`; aqui
os 11 vão dentro dele, numa tabela. O GLib abre programas só com `posix_spawn()`,
e o GTK acha componentes das telas pelo nome sem `dlsym()`. `apk del xfce4` volta
ao IceWM. Não há gerenciador de sessão nem o painel de configurações do Xfce.

No terminal, `startx` faz o mesmo que o botão e espera a sessão acabar: "Log Out"
no menu do Xfce, ou Ctrl+C. Ele abre o `~/.xinitrc`, se existir. Para a máquina
ligar direto na tela gráfica, ponha `startx` no `/etc/rc.local`.

`apk add clang make` põe o compilador dentro da máquina: C e C++, com a musl e a
libc++, gerando programas wasm que rodam ali mesmo. Um programa pequeno em C leva
0,1 s para compilar no navegador. A receita é a de tombl/distro#437.

O `servir.js` também é o relay de rede: cada conexão TCP da máquina vira um
WebSocket, e o DNS passa por HTTP. UDP só sai para os destinos da variável
`RELAY_UDP` (`ip:porta` ou `*:porta`, separados por vírgula; o padrão é
`*:7844`, do Cloudflare Tunnel). ICMP não sai, então `ping` para fora
não responde. Endereços de redes internas são recusados. Quem alcança o relay
sai pelo IP dele; por isso ele só escuta em 127.0.0.1, e publicá-lo exige um
proxy com senha. Sem relay (só arquivos estáticos), a página cai para
HTTP via `fetch()`, sujeito a CORS.

## Compilar

    nix build .#site
    nix build .#checks.x86_64-linux.namespaces
    node testes/pagina.mjs http://127.0.0.1:8080/   # com o servir.js no ar
    PASSOS=$(cat testes/tela.passos.json) node --experimental-websocket testes/tela.mjs http://127.0.0.1:8080/
