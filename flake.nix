{
  description = "Containers Linux dentro de um kernel WebAssembly";

  # Commit do tombl/distro#304: o par testado do kernel com namespaces
  # (tombl/linux#90). Kernel e biblioteca JavaScript precisam andar juntos.
  inputs.lowland.url = "github:tombl/distro/f42ad67d481b795888f987cff44d62a8abf14165";
  inputs.cloudflared-rs = {
    url = "github:eloirotava/cloudflared-rs/62b6c7dfd0fab5794ed4da06b4bbebf092ba4e14";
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
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      escopo = lowland.legacyPackages.${system}.overrideScope (
        _final: prev: {
          # Só o que o cloudflared-rs usa: o catálogo inteiro puxa a fonte do
          # kernel. A Lowland adapta o mio até a 1.2.0; o remendo serve na 1.2.2.
          rust-crate-patches = prev.rust-crate-patches // {
            entries = builtins.filter (e: e.package == "libc") prev.rust-crate-patches.entries ++ [
              {
                alias = "mio_1_2_2";
                package = "mio";
                path = pkgs.runCommand "mio-1.2.2-wasm32-linux" { } ''
                  tar -xzf ${
                    pkgs.fetchurl {
                      url = "https://static.crates.io/crates/mio/mio-1.2.2.crate";
                      sha256 = "30d65c71f1ce40ab09135ce117d742b9f8a19ff91a41a8b57ed50bc2de59c427";
                    }
                  }
                  mv mio-1.2.2 $out
                  patch -p1 -d $out < ${lowland}/distro/by-name/rust-compat/mio-wasm32-linux.patch
                '';
              }
              # O Tokio trata todo wasm como se não houvesse sistema por baixo.
              {
                alias = "tokio_1_53_1";
                package = "tokio";
                path = pkgs.runCommand "tokio-1.53.1-wasm32-linux" { } ''
                  tar -xzf ${
                    pkgs.fetchurl {
                      url = "https://static.crates.io/crates/tokio/tokio-1.53.1.crate";
                      sha256 = "202caea871b69668250d242070849eb495be178ed697a3e98aebce5bc81a0bed";
                    }
                  }
                  mv tokio-1.53.1 $out
                  grep -rl 'target_family = "wasm"' $out/Cargo.toml $out/src | xargs sed -i \
                    's/target_family = "wasm"/all(target_family = "wasm", not(target_os = "linux"))/g'
                '';
              }
            ];
          };
          linux = prev.linux.overrideAttrs (old: {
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

      cloudflared = escopo.rustPlatform.buildRustPackage {
        pname = "cloudflared-rs";
        version = "0.1.0";
        src = cloudflared-rs;
        cargoLock.lockFile = "${cloudflared-rs}/Cargo.lock";
        # Os testes só rodam na máquina wasm; aqui são compilados e guardados.
        outputs = [
          "out"
          "testes"
        ];
        postInstall = ''
          teste=$(find target -path '*deps/cloudflared_rs-*' -type f ! -name '*.d' -newer Cargo.toml \
            -exec grep -lq quic_loopback_round_trip {} \; -print | head -1)
          [ -n "$teste" ] || { find target -path '*deps/cloudflared*'; exit 1; }
          install -Dm755 "$teste" $testes/bin/cloudflared-testes
        '';
      };

      # A mesma imagem em dois formatos: erofs para a sessão temporária e ext4
      # para o disco que fica no navegador.
      imagem = {
        name = "caixas-rootfs";
        packages = base ++ [
          escopo.ca-certificates
          htop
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

      site = pkgs.runCommand "caixas-site" { } ''
        mkdir -p $out/lowland $out/xterm
        cp -rL ${escopo.jsPackages.lowland}/{dist,assets,LICENSE} $out/lowland/
        chmod -R u+w $out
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
        cp ${rootfs} $out/rootfs.erofs
        gzip -9 -n < ${disco} > $out/rootfs.ext4.gz
      '';
    in
    {
      packages.${system} = {
        inherit
          cloudflared
          htop
          rootfs
          site
          ;
        kernel = escopo.linux;
        default = site;
      };

      checks.${system} = {
        namespaces = escopo.vm-test.installedTest {
        name = "caixas-namespaces";
        init = ./testes/namespaces.sh;
        contents = base;
        cpus = 2;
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
