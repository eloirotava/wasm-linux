# Os remendos de crates da Lowland que o cloudflared-rs usa, mais os que faltam
# lá. O catálogo inteiro puxaria a fonte do kernel.
{
  lib,
  pkgs,
  lowland,
  entries,
}:

let
  crate =
    {
      nome,
      versao,
      sha256,
      remendo,
    }:
    {
      alias = "${nome}_${lib.replaceStrings [ "." ] [ "_" ] versao}";
      package = nome;
      path = pkgs.runCommand "${nome}-${versao}-wasm32-linux" { } ''
        tar -xzf ${
          pkgs.fetchurl {
            url = "https://static.crates.io/crates/${nome}/${nome}-${versao}.crate";
            inherit sha256;
          }
        }
        mv ${nome}-${versao} $out
        cd $out
        ${remendo}
      '';
    };
in
builtins.filter (entry: entry.package == "libc") entries
++ map crate [
  {
    # A Lowland adapta até a 1.2.0; o mesmo remendo serve.
    nome = "mio";
    versao = "1.2.2";
    sha256 = "30d65c71f1ce40ab09135ce117d742b9f8a19ff91a41a8b57ed50bc2de59c427";
    remendo = "patch -p1 < ${lowland}/distro/by-name/rust-compat/mio-wasm32-linux.patch";
  }
  {
    # O Tokio trata todo wasm como se não houvesse sistema por baixo.
    nome = "tokio";
    versao = "1.53.1";
    sha256 = "202caea871b69668250d242070849eb495be178ed697a3e98aebce5bc81a0bed";
    remendo = ''
      grep -rl 'target_family = "wasm"' Cargo.toml src | xargs sed -i \
        's/target_family = "wasm"/all(target_family = "wasm", not(target_os = "linux"))/g'
    '';
  }
]
