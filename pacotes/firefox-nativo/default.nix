# O Firefox como programa da máquina, por etapas. Por enquanto, só o motor de
# JavaScript (SpiderMonkey) e o seu terminal, `js`.
{
  pkgs,
  lib,
  stdenv,
  platform,
  rust-toolchain,
  lowland,
}:

let
  versao = "153.9.0";
  llvm = pkgs.llvmPackages_22;
  rust = "${lowland}/distro/by-name/rust-toolchain";

  src = pkgs.fetchurl {
    url = "https://archive.mozilla.org/pub/firefox/releases/${versao}esr/source/firefox-${versao}esr.source.tar.xz";
    sha256 = "ddfc6ee6a3c1ee1af70630a09e1273325dfaec3de3ee42dd56e0c5397b04fd56";
  };
in
{
  spidermonkey = stdenv.mkDerivation {
    pname = "spidermonkey";
    version = versao;
    inherit src;

    # A árvore inteira tem mais de 300 mil arquivos; estes o motor não usa.
    unpackPhase = ''
      mkdir fonte
      tar -xJf $src -C fonte --strip-components=1 \
        --exclude='*/testing/web-platform' --exclude='*/js/src/tests' \
        --exclude='*/js/src/jit-test' --exclude='*/third_party/libwebrtc' \
        --exclude='*/mobile/android' --exclude='*/dom/canvas/test'
      cd fonte
    '';

    postPatch = ''
      python3 -I ${./adaptar.py} .
      # A libc do Rust, com a ABI deste Linux.
      patch -p1 -d third_party/rust/libc < ${rust}/libc-0.2.186-compat.patch
      patch -p1 -d third_party/rust/libc < ${rust}/libc-wasm32-linux.patch
      sed -i 's/"files":{[^}]*}/"files":{}/' third_party/rust/libc/.cargo-checksum.json
      patchShebangs --build build config js mach python third_party/python
    '';

    nativeBuildInputs = [
      pkgs.m4
      pkgs.perl
      pkgs.pkg-config
      pkgs.python3
      pkgs.rust-cbindgen
      pkgs.unzip
      pkgs.which
      pkgs.zip
    ];

    maxMemory = 4 * 1024 * 1024 * 1024;
    enableParallelBuilding = true;
    dontUpdateAutotoolsGnuConfigScripts = true;

    configurePhase = ''
      runHook preConfigure
      export MOZBUILD_STATE_PATH=$NIX_BUILD_TOP/mozbuild HOME=$NIX_BUILD_TOP
      export MACH_BUILD_PYTHON_NATIVE_PACKAGE_SOURCE=none
      export MOZ_BUILD_DATE=20261223000000
      export HOST_CC=${llvm.clang}/bin/clang HOST_CXX=${llvm.clang}/bin/clang++
      export RUSTC=${rust-toolchain.rustc}/bin/rustc CARGO=${rust-toolchain.cargo}/bin/cargo
      export WASM_MUSL_SYSROOT=${stdenv.cc.libc}
      export AR=llvm-ar RANLIB=llvm-ranlib NM=llvm-nm
      unset CONFIG_SITE
      mkdir ../obj && cd ../obj
      ../fonte/js/src/configure \
        --prefix=/ \
        --host=${pkgs.stdenv.buildPlatform.config} \
        --target=${platform.targetTriple} \
        --disable-bootstrap \
        --disable-jit \
        --enable-portable-baseline-interp \
        --enable-portable-baseline-interp-force \
        --disable-shared-js \
        --disable-jemalloc \
        --disable-tests \
        --disable-debug \
        --disable-debug-symbols \
        --disable-strip \
        --enable-optimize=-O2 \
        --without-intl-api \
        --without-system-zlib \
        --disable-readline || { tail -120 config.log; exit 1; }
      runHook postConfigure
    '';

    buildPhase = ''
      runHook preBuild
      make -k -j$NIX_BUILD_CORES
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      install -Dm755 dist/bin/js $out/bin/js
      ls -l $out/bin
      runHook postInstall
    '';
  };
}
