{ stdenv, src }:

# Só o `wg`. O wg-quick depende de iptables ou nft, que ainda não existem aqui.
stdenv.mkDerivation {
  pname = "wireguard-tools";
  version = "1.0.20260223";
  inherit src;
  sourceRoot = "source/src";
  makeFlags = [
    "PLATFORM=linux"
    "PREFIX=/usr"
    "WITH_BASHCOMPLETION=no"
    "WITH_WGQUICK=no"
    "WITH_SYSTEMDUNITS=no"
  ];
  installPhase = "install -Dm755 wg $out/bin/wg";
}
