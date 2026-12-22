# wasm-caixas

Containers no estilo LXC dentro de um kernel Linux compilado para WebAssembly.
Não há emulação de CPU: o kernel é um módulo wasm e cada processo também.

O kernel é o [tombl/linux](https://github.com/tombl/linux) e a base (musl,
BusyBox, `apk` e pacotes para wasm32) é a
[Lowland](https://github.com/tombl/distro). Este repositório acrescenta a
configuração de rede para containers (veth, bridge, nf_tables), uma imagem
mínima, os testes e a página.

A imagem segue a receita do Alpine (musl + BusyBox + apk), mas não é o Alpine:
ele não publica binários para wasm, e os pacotes vêm do repositório da Lowland.

## Etapas

- [x] 1. Shell no navegador, com namespaces, veth e bridge no kernel
- [ ] 2. Comando `caixa`: criar, entrar, parar, remover
- [ ] 3. Internet nos containers: NAT no kernel e relay por WebSocket
- [ ] 4. Disco persistente no navegador (OPFS)

## Usar

Baixe o artefato `site` da última execução em Actions e rode:

    node servir.js site 8080

Abra `http://127.0.0.1:8080/`. É preciso Chrome ou Edge 137+, Firefox 131+ ou
Safari 18.4+. `?cpus=2` limita os processadores da máquina.

Por enquanto só HTTP sai da máquina, refeito pela página como `fetch()`; o
destino precisa permitir CORS.

## Compilar

    nix build .#site
    nix build .#checks.x86_64-linux.namespaces
