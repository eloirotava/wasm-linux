{
  description = "Containers Linux dentro de um kernel WebAssembly";

  # Commit do tombl/distro#304: ferramentas, programas e a biblioteca JavaScript.
  # O kernel é o nosso (pacotes/linux), com a mesma interface para o JavaScript.
  inputs.lowland.url = "github:tombl/distro/f42ad67d481b795888f987cff44d62a8abf14165";
  inputs.cloudflared-rs = {
    url = "github:eloirotava/cloudflared-rs/62b6c7dfd0fab5794ed4da06b4bbebf092ba4e14";
    flake = false;
  };
  inputs.wireguard-tools = {
    url = "github:WireGuard/wireguard-tools/49ce333da02056ae7b22ee2aeb6afe8aaed79b19";
    flake = false;
  };
  # A receita do clang ainda está em revisão (tombl/distro#437); as ferramentas
  # são as mesmas do commit de cima.
  inputs.lowland-clang = {
    url = "github:tombl/distro/1ad462289c5d904a3269479d22e300f273c3a252";
    flake = false;
  };
  inputs.nixpkgs.follows = "lowland/nixpkgs";

  nixConfig = {
    extra-substituters = [ "https://linuxwasm.cachix.org" ];
    extra-trusted-public-keys = [
      "linuxwasm.cachix.org-1:+z2SehaESo/3sYp7afTgyXBHUkSj/Y+BokzAkWZEmeM="
    ];
  };

  outputs =
    {
      nixpkgs,
      lowland,
      cloudflared-rs,
      wireguard-tools,
      lowland-clang,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      escopo = lowland.legacyPackages.${system}.overrideScope (
        _final: prev: {
          rust-crate-patches = prev.rust-crate-patches // {
            entries = import ./pacotes/crates.nix {
              inherit (nixpkgs) lib;
              inherit pkgs lowland;
              inherit (prev.rust-crate-patches) entries;
            };
          };
          linux = prev.linux.overrideAttrs (old: {
            # O porte do tombl/linux (f7203d5e25dd, sobre o 7.1.5) levado ao 7.4.
            # Os cabeçalhos da libc continuam os dele: os programas não mudam.
            version = "7.4";
            src = pkgs.fetchurl {
              url = "https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz";
              sha256 = "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6";
            };
            patches = [ ./pacotes/linux/wasm-7.4.patch ];
            # Mostra todos os erros de uma vez, em vez de parar no primeiro.
            # O 7.4 ligaria as ferramentas auxiliares com lld, que aqui só faz wasm.
            env = old.env // {
              MAKEFLAGS = "-k";
              HOSTLDFLAGS = "-fuse-ld=ld";
            };
            postPatch = (old.postPatch or "") + ''
              cat ${./kernel.config} >> arch/wasm/configs/defconfig
            '';
            # Uma opção com dependência faltando some do .config sem aviso.
            preInstall = ''
              grep -E '^CONFIG_' ${./kernel.config} | while read -r opcao; do
                grep -qxF "$opcao" .config || { echo "fora do .config: $opcao" >&2; exit 1; }
              done
              cp .config $out/config
            '';
          });
        }
      );

      base = [
        escopo.busybox
        escopo.apk-tools
        escopo.util-linux
      ];

      htop = pkgs.callPackage ./pacotes/htop.nix { inherit (escopo) stdenv ncurses; };

      wg = pkgs.callPackage ./pacotes/wireguard-tools.nix {
        inherit (escopo) stdenv;
        src = wireguard-tools;
      };

      clang = escopo.callPackage "${lowland-clang}/distro/by-name/clang/package.nix" { };

      firefox-nativo = escopo.callPackage ./pacotes/firefox-nativo { inherit lowland; };
      inherit (firefox-nativo) spidermonkey;
      firefox-navegador = escopo.callPackage ./pacotes/firefox-navegador {
        inherit lowland x11 gtk xfce firefox-nativo;
      };

      chromium-ambiente = escopo.callPackage ./pacotes/chromium-nativo {
        inherit (firefox-navegador) mmap;
        inherit x11;
      };
      chromium = pkgs.runCommand "chromium" { } ''
        mkdir -p $out/usr/lib
        cp -r ${builtins.path { name = "chromium-pasta"; path = builtins.getEnv "CHROMIUM_PASTA"; }} $out/usr/lib/chromium
        chmod -R u+w $out/usr/lib/chromium; chmod 755 $out/usr/lib/chromium/content_shell
      '';
      # O d8 já compilado vem de fora do Nix, em D8_PASTA (--impure).
      d8 = pkgs.runCommand "d8" { } ''
        install -Dm755 ${builtins.path { name = "d8-pasta"; path = builtins.getEnv "D8_PASTA"; }}/d8 $out/bin/d8
      '';

      nano = pkgs.callPackage ./pacotes/nano.nix { inherit (escopo) stdenv ncurses; };

      # O que a máquina instala com `apk add`, além do repositório da Lowland.
      apk = escopo.callPackage "${lowland}/distro/build-support/apk" {
        tools = escopo.apk-tools-host;
      };
      repositorio = apk.mkRepository {
        name = "wasm-linux";
        packages = {
          inherit (escopo) make;
          inherit
            clang
            cloudflared
            gtk-dados
            htop
            mousepad
            nano
            wg
            xfce4
            ;
        };
      };

      x11 = pkgs.callPackage ./pacotes/x11 { inherit (escopo) stdenv zlib openssl; };
      gtk = pkgs.callPackage ./pacotes/gtk {
        inherit (escopo) stdenv zlib;
        inherit x11;
      };
      xfce = pkgs.callPackage ./pacotes/xfce {
        inherit (escopo) stdenv;
        inherit x11 gtk;
      };
      inherit (gtk) mousepad gtk-dados;
      inherit (xfce) xfce4;
      cloudflared = pkgs.callPackage ./pacotes/cloudflared.nix {
        inherit (escopo) rustPlatform;
        src = cloudflared-rs;
      };

      # A mesma imagem em dois formatos: erofs para a sessão temporária e ext4
      # para o disco que fica no navegador.
      imagem = {
        name = "caixas-rootfs";
        packages = base ++ [
          escopo.ca-certificates
          htop
          wg
        ];
        files = {
          "/etc/profile" = ./web/profile;
          "/etc/passwd" = pkgs.writeText "passwd" "root:x:0:0:root:/root:/bin/sh\n";
          "/etc/group" = pkgs.writeText "group" "root:x:0:\n";
          "/root/.keep" = pkgs.writeText "keep" "";
          "/etc/apk/keys/site.rsa.pub" = "${lowland}/apps/site/keys/site.rsa.pub";
          "/etc/apk/repositories" = pkgs.writeText "repositories" ''
            http://assets.low.land/apk/wasm32/Packages.adb
          '';
        };
        # O kernel escreve ali o servidor de nomes que recebe em ip=.
        links."/etc/resolv.conf" = "../proc/net/pnp";
        links."/etc/mtab" = "../proc/self/mounts";
      };
      rootfs = escopo.mkImage imagem;
      disco = escopo.mkImage (
        imagem
        // {
          format = "ext4";
          size = "1G";
        }
      );

      xterm = pkgs.fetchurl {
        url = "https://registry.npmjs.org/@xterm/xterm/-/xterm-6.0.0.tgz";
        hash = "sha512-TQwDdQGtwwDt+2cgKDLn0IRaSxYu1tSUjgKarSDkUM0ZNiSRXFpjxEsvc/Zgc5kq5omJ+V0a8/kIM2WD3sMOYg==";
      };
      xterm-fit = pkgs.fetchurl {
        url = "https://registry.npmjs.org/@xterm/addon-fit/-/addon-fit-0.11.0.tgz";
        hash = "sha512-jYcgT6xtVYhnhgxh3QgYDnnNMYTcf8ElbxxFzX0IZo+vabQqSPAjC3c1wJrKB5E19VwQei89QCiZZP86DCPF7g==";
      };

      firefox = pkgs.callPackage ./pacotes/firefox.nix { };
      # O Chromium já ligado vem de fora do Nix, em CHROMIUM_PASTA (--impure).
      chromium-pronto = pkgs.stdenvNoCC.mkDerivation {
        pname = "chromium";
        version = "154.0.8037.57";
        passthru.apk = {
          version = "154.0.8037.57-r1";
          depends = [ "gtk-dados" ];
        };
        src = builtins.path {
          name = "chromium-pasta";
          path = builtins.getEnv "CHROMIUM_PASTA";
        };
        nativeBuildInputs = [ pkgs.python3 ];
        dontFixup = true;
        installPhase = ''
          p=$out/usr/lib/chromium
          mkdir -p $p
          cp *.pak $p/
          python3 ${./pacotes/chromium-pacote/sem_nomes.py} content_shell $p/content_shell
          chmod 755 $p/content_shell
          install -Dm755 ${./pacotes/chromium-pacote/chromium} $out/bin/chromium
          install -Dm644 ${./pacotes/chromium-pacote/chromium.desktop} $out/share/applications/chromium.desktop
          install -Dm644 ${./pacotes/chromium-pacote/icone48.png} $out/share/icons/hicolor/48x48/apps/chromium.png
          install -Dm644 ${./pacotes/chromium-pacote/icone128.png} $out/share/icons/hicolor/128x128/apps/chromium.png
        '';
      };
      firefox-pronto = pkgs.stdenvNoCC.mkDerivation {
        pname = "firefox";
        version = "153.9.0";
        passthru.apk.depends = [ "gtk-dados" ];
        src = builtins.path {
          name = "firefox-pasta";
          path = builtins.getEnv "FIREFOX_PASTA";
        };
        dontFixup = true;
        installPhase = ''
          mkdir -p $out/usr/lib $out/bin
          cp -r . $out/usr/lib/firefox
          sed -i -E 's#/nix/store/[0-9a-z]{32}-##g' \
            $out/usr/lib/firefox/chrome/toolkit/content/global/buildconfig.html
          cat ${./pacotes/firefox-navegador/wasm.js} >> $out/usr/lib/firefox/browser/defaults/preferences/firefox.js
          ln -s ../usr/lib/firefox/firefox $out/bin/firefox
          install -Dm644 ${./pacotes/firefox-navegador/firefox.desktop} $out/share/applications/firefox.desktop
          for n in 16 32 48 64 128; do
            install -Dm644 $out/usr/lib/firefox/browser/chrome/icons/default/default$n.png \
              $out/share/icons/hicolor/''${n}x$n/apps/firefox.png
          done
        '';
      };

      site = pkgs.runCommand "caixas-site" { } ''
        mkdir -p $out/lowland $out/xterm
        cp -rL ${escopo.jsPackages.lowland}/{dist,assets,LICENSE} $out/lowland/
        chmod -R u+w $out
        patch -p1 -d $out/lowland < ${./web/lowland-udp.patch}
        patch -p1 -d $out/lowland < ${./web/lowland-ponteiros.patch}
        # A imagem é a nossa; as que vêm no pacote não são usadas.
        rm -f $out/lowland/assets/{rootfs,builder}.erofs
        for pacote in ${xterm} ${xterm-fit}; do
          tar -xzf $pacote
          cp package/lib/*.mjs $out/xterm/
          [ ! -d package/css ] || cp package/css/xterm.css package/LICENSE $out/xterm/
          rm -r package
        done
        cp ${./web/index.html} $out/index.html
        cp ${./web/rede.js} $out/rede.js
        cp ${./web/disco.js} $out/disco.js
        cp ${./web/disco-worker.js} $out/disco-worker.js
        cp ${./web/pacotes.js} $out/pacotes.js
        cp ${./web/startx} $out/startx
        cp -r ${repositorio} $out/apk
        cp ${rootfs} $out/rootfs.erofs
        gzip -9 -n < ${disco} > $out/rootfs.ext4.gz
        cp ${./web/tela.js} $out/tela.js
        cp -r ${firefox} $out/firefox
        cp ${x11.arquivo} $out/x11.tar.gz
        sha256sum < ${x11.arquivo} | cut -c1-16 > $out/x11.tar.gz.versao
      '';
    in
    {
      packages.${system} = {
        inherit
          clang
          cloudflared
          firefox
          htop
          mousepad
          nano
          repositorio
          rootfs
          site
          spidermonkey
          wg
          xfce4
          ;
        kernel = escopo.linux;
        firefox-ambiente = firefox-navegador.ambiente;
        inherit chromium-ambiente;
        # O Firefox já convertido vem de fora do Nix, em FIREFOX_PASTA (--impure).
        firefox-disco = escopo.mkImage {
          name = "firefox-disco";
          packages = [
            escopo.busybox
            x11.dados
            gtk-dados
            firefox-pronto
          ];
          files = {
            "/init" = {
              source = ./testes/firefox.sh;
              mode = "0755";
            };
            "/vm-test-setup-dev-fd" = {
              source = "${lowland}/distro/build-support/vm-test/setup-dev-fd.sh";
              mode = "0755";
            };
            "/vm-test-init" = {
              source = "${escopo.vm-test.testInit}/bin/vm-test-init";
              mode = "0755";
            };
          };
          format = "ext4";
          size = "1G";
        };
        # O Chromium já ligado vem de fora do Nix, em CHROMIUM_PASTA (--impure).
        chromium-disco = escopo.mkImage {
          name = "chromium-disco";
          packages = [
            escopo.busybox
            x11.dados
            chromium
          ];
          files = {
            "/x11.tar.gz".source = x11.arquivo;
            "/init" = {
              source = ./testes/chromium.sh;
              mode = "0755";
            };
            "/vm-test-setup-dev-fd" = {
              source = "${lowland}/distro/build-support/vm-test/setup-dev-fd.sh";
              mode = "0755";
            };
            "/vm-test-init" = {
              source = "${escopo.vm-test.testInit}/bin/vm-test-init";
              mode = "0755";
            };
          };
          format = "ext4";
          size = "1G";
        };
        chromium-repositorio = apk.mkRepository {
          name = "chromium";
          packages = { inherit gtk-dados chromium-pronto; };
        };
        firefox-repositorio = apk.mkRepository {
          name = "firefox";
          packages = { inherit gtk-dados firefox-pronto; };
        };
        firefox-bancada = pkgs.linkFarm "firefox-bancada" {
          node = pkgs.nodejs_26;
          inherit (escopo.vm-test) runner;
          machine = pkgs.runCommand "machine-com-ponteiros" { } ''
            cp -r ${escopo.jsPackages.lowland.machine} $out
            chmod -R u+w $out
            patch -p1 -d $out < ${./web/lowland-ponteiros.patch}
          '';
          initramfs = escopo.vm-test.bootInitramfs;
        };
        apk = escopo.apk-tools-host;
        x11 = pkgs.linkFarm "x11" (map (p: { name = p.pname; path = p; }) x11.pacotes);
        default = site;
      };

      checks.${system} = {
        namespaces = escopo.vm-test.installedTest {
          name = "caixas-namespaces";
          init = ./testes/namespaces.sh;
          contents = base;
          cpus = 2;
        };
        wireguard = escopo.vm-test.installedTest {
          name = "caixas-wireguard";
          init = ./testes/wireguard.sh;
          contents = base ++ [ wg ];
          cpus = 2;
        };
        clang = escopo.vm-test.installedTest {
          name = "caixas-clang";
          init = ./testes/clang.sh;
          contents = [
            escopo.busybox
            escopo.make
            clang
          ];
          cpus = 4;
        };
        spidermonkey = escopo.vm-test.installedTest {
          name = "caixas-spidermonkey";
          init = ./testes/spidermonkey.sh;
          contents = [
            escopo.busybox
            spidermonkey
          ];
          cpus = 4;
        };
        d8 = escopo.vm-test.installedTest {
          name = "caixas-d8";
          init = ./testes/d8.sh;
          contents = [
            escopo.busybox
            d8
          ];
          cpus = 4;
        };
        # Os testes do próprio projeto, com uma Cloudflare falsa em 127.0.0.1.
        cloudflared = escopo.vm-test.installedTest {
          name = "caixas-cloudflared";
          init = ./testes/cloudflared.sh;
          contents = [
            escopo.busybox
            cloudflared
          ];
          files."/bin/cloudflared-testes" = "${cloudflared.testes}/bin/cloudflared-testes";
          cpus = 2;
        };
      };
    };
}
