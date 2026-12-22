{ rustPlatform, src }:

rustPlatform.buildRustPackage {
  pname = "cloudflared-rs";
  version = "0.1.0";
  inherit src;
  cargoLock.lockFile = "${src}/Cargo.lock";
  # Os testes só rodam na máquina wasm; aqui são compilados e guardados.
  outputs = [
    "out"
    "testes"
  ];
  postInstall = ''
    teste=$(find target -path '*deps/cloudflared_rs-*' -type f ! -name '*.d' \
      -exec grep -q quic_loopback_round_trip {} \; -print -quit)
    [ -n "$teste" ] || { find target -path '*deps/cloudflared*'; exit 1; }
    install -Dm755 "$teste" $testes/bin/cloudflared-testes
  '';
}
