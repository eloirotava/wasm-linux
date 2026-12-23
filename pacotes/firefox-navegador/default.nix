# O Firefox inteiro como programa da máquina. É grande demais para uma compilação
# do Nix que recomeça do zero a cada erro: aqui fica só o ambiente, e quem
# compila é o compilar.sh, com sccache entre uma rodada e outra.
{
  pkgs,
  lib,
  stdenv,
  platform,
  rust-toolchain,
  lowland,
  x11,
  gtk,
  xfce,
  firefox-nativo,
}:

let
  llvm = pkgs.llvmPackages_22;

  libice = x11.autotools {
    nome = "libice";
    configureFlags = [ "--disable-docs" "--disable-specs" ];
  };
  libsm = x11.autotools {
    nome = "libsm";
    deps = [ libice ];
    configureFlags = [ "--without-libuuid" "--disable-docs" ];
  };

  deps = [
    gtk.gtk
    xfce.dbus
    libsm
  ];
  todas = lib.unique (deps ++ lib.concatMap (d: d.todas or [ ]) deps);

  pkgconf = pkgs.writeShellScriptBin "pkg-config" ''
    exec ${pkgs.pkg-config-unwrapped}/bin/pkg-config --define-prefix --static "$@"
  '';

  mmap = stdenv.mkDerivation {
    name = "mmap-zinho";
    src = ./mmap;
    buildPhase = "$CC -O2 -Wall -I. -c mmap.c && $AR rcs libmmapzinho.a mmap.o";
    installPhase = ''
      install -Dm644 libmmapzinho.a $out/lib/libmmapzinho.a
      install -Dm644 sys/mman.h $out/include/sys/mman.h
    '';
  };

  mozconfig = pkgs.writeText "mozconfig" ''
    ac_add_options --enable-application=browser
    ac_add_options --host=${pkgs.stdenv.buildPlatform.config}
    ac_add_options --target=${platform.targetTriple}
    ac_add_options --enable-default-toolkit=cairo-gtk3-x11-only
    ac_add_options --disable-bootstrap
    ac_add_options --disable-jit
    ac_add_options --enable-portable-baseline-interp
    ac_add_options --enable-portable-baseline-interp-force
    ac_add_options --disable-jemalloc
    ac_add_options --disable-tests
    ac_add_options --disable-debug
    ac_add_options --disable-debug-symbols
    ac_add_options --disable-strip
    ac_add_options --disable-install-strip
    ac_add_options --enable-optimize=-O2
    ac_add_options --disable-crashreporter
    ac_add_options --disable-updater
    ac_add_options --disable-backgroundtasks
    ac_add_options --disable-webrtc
    ac_add_options --disable-accessibility
    ac_add_options --disable-synth-speechd
    ac_add_options --disable-necko-wifi
    ac_add_options --disable-parental-controls
    ac_add_options --disable-ctypes
    ac_add_options --disable-forkserver
    ac_add_options --disable-audio-backends
    ac_add_options --without-wasm-sandboxed-libraries
    ac_add_options --with-libclang-path=${llvm.libclang.lib}/lib
    ac_add_options --with-ccache=${pkgs.sccache}/bin/sccache
    mk_add_options MOZ_OBJDIR=@TOPSRCDIR@/../obj
  '';
in
{
  inherit mmap;

  ambiente = stdenv.mkDerivation {
    name = "firefox-ambiente";
    inherit (firefox-nativo.spidermonkey) src;
    nativeBuildInputs = [
      pkgconf
      pkgs.pkg-config-unwrapped
      pkgs.m4
      pkgs.nodejs
      pkgs.patch
      pkgs.perl
      pkgs.python3
      pkgs.rust-cbindgen
      pkgs.sccache
      pkgs.unzip
      pkgs.which
      pkgs.zip
    ];
    buildInputs = todas ++ [ pkgs.xorgproto ];
    PKG_CONFIG = "${pkgconf}/bin/pkg-config";
    PKG_CONFIG_PATH = lib.concatStringsSep ":" (
      lib.concatMap (d: [
        "${d}/lib/pkgconfig"
        "${d}/share/pkgconfig"
      ]) (todas ++ [ pkgs.xorgproto ])
    );
    NIX_CFLAGS_COMPILE = "-I${mmap}/include";
    maxMemory = 4 * 1024 * 1024 * 1024;

    MOZCONFIG = mozconfig;
    HOST_CC = "${llvm.clang}/bin/clang";
    HOST_CXX = "${llvm.clang}/bin/clang++";
    RUSTC = "${rust-toolchain.rustc}/bin/rustc";
    CARGO = "${rust-toolchain.cargo}/bin/cargo";
    WASM_MUSL_SYSROOT = "${stdenv.cc.libc}";
    MMAP_ZINHO = "${mmap}/lib/libmmapzinho.a";
    REMENDOS_LIBC = "${lowland}/distro/by-name/rust-toolchain";
    MACH_BUILD_PYTHON_NATIVE_PACKAGE_SOURCE = "none";
    MOZ_BUILD_DATE = "20261223000000";
    dontUnpack = true;
    installPhase = "touch $out";
  };
}
