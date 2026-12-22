{
  description = "Containers Linux dentro de um kernel WebAssembly";

  # Commit do tombl/distro#304: o par testado do kernel com namespaces
  # (tombl/linux#90). Kernel e biblioteca JavaScript precisam andar juntos.
  inputs.lowland.url = "github:tombl/distro/f42ad67d481b795888f987cff44d62a8abf14165";
  inputs.nixpkgs.follows = "lowland/nixpkgs";

  nixConfig = {
    extra-substituters = [ "https://linuxwasm.cachix.org" ];
    extra-trusted-public-keys = [
      "linuxwasm.cachix.org-1:+z2SehaESo/3sYp7afTgyXBHUkSj/Y+BokzAkWZEmeM="
    ];
  };

  outputs =
    { nixpkgs, lowland, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      escopo = lowland.legacyPackages.${system}.overrideScope (
        _final: prev: {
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

      rootfs = escopo.mkImage {
        name = "caixas-rootfs";
        packages = base;
        files = {
          "/init" = {
            source = ./web/init.sh;
            mode = "0755";
          };
          "/etc/apk/keys/site.rsa.pub" = "${lowland}/apps/site/keys/site.rsa.pub";
          "/etc/apk/repositories" = pkgs.writeText "repositories" ''
            http://assets.low.land/apk/wasm32/Packages.adb
          '';
          "/etc/resolv.conf" = pkgs.writeText "resolv.conf" ''
            nameserver 192.0.2.1
          '';
        };
      };

      site = pkgs.runCommand "caixas-site" { } ''
        mkdir -p $out/static
        cp -rL ${escopo.apps.site.assets}/. $out/static/
        cp -rL ${lowland}/apps/site/vendor $out/vendor
        cp ${./web/index.html} $out/index.html
        cp ${rootfs} $out/rootfs.erofs
      '';
    in
    {
      packages.${system} = {
        inherit rootfs site;
        kernel = escopo.linux;
        default = site;
      };

      checks.${system}.namespaces = escopo.vm-test.installedTest {
        name = "caixas-namespaces";
        init = ./testes/namespaces.sh;
        contents = base;
        cpus = 2;
      };
    };
}
