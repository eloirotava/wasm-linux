# Xfce para wasm. Cada programa é um arquivo só, com os plugins embutidos.
{
  lib,
  pkgs,
  stdenv,
  x11,
  gtk,
}:

let
  inherit (gtk) meson nativas converter;

  debian = nome: version: arquivo: sha256: {
    inherit version;
    src = pkgs.fetchurl {
      url = "https://deb.debian.org/debian/pool/main/${arquivo}";
      inherit sha256;
    };
  };

  # Só é chamado com a visibilidade ligada, e o Meson exige que exista.
  sem-visibilidade = pkgs.writeShellScriptBin "xdt-gen-visibility" "exit 1";
  ferramentas = nativas ++ [ sem-visibilidade ];

  autotools =
    args:
    x11.autotools (
      {
        NIX_CFLAGS_COMPILE = "-Wno-cast-function-type-mismatch";
      }
      // args
      // {
        ferramentas = ferramentas ++ [ pkgs.gettext ];
        configureFlags = [
          "--disable-visibility"
          "--disable-linker-opts"
          "--enable-debug=no"
          "ac_cv_func_mmap=no"
        ]
        ++ (args.configureFlags or [ ]);
      }
    );

  # O ligador descarta de uma biblioteca estática o arquivo que ninguém cita, e com
  # ele os recursos embutidos que se registram sozinhos. Esta citação os prende.
  prender = nome: arquivo: ''
    printf '%s\n' 'extern GResource *${nome}_get_resource (void);' \
      '__attribute__ ((used)) static GResource *(*const recursos_embutidos) (void) = ${nome}_get_resource;' >> ${arquivo}
  '';

  memoria = 512 * 1024 * 1024;
in
rec {
  dbus = meson {
    nome = "dbus";
    origem =
      debian "dbus" "1.16.6" "d/dbus/dbus_1.16.6.orig.tar.xz"
        "b22886548ec21a2a8347b47f32f0b97ec911c4cac86c421dc1e9ac52ed4d354a";
    deps = [ x11.expat ];
    postPatch = ''
      patchShebangs --build .
      # Sem fork(): quem chama já trata a falha.
      sed -i 's/\bfork ()/((pid_t) -1)/' dbus/*.c tools/*.c test/*.c
    '';
    mesonFlags = [
      "-Dtraditional_activation=false"
      "-Duser_session=false"
      "-Druntime_dir=/tmp"
      "-Dsystem_socket=/tmp/dbus-sistema"
      "-Ddbus_session_bus_listen_address=unix:path=/tmp/dbus-sessao"
      "-Ddbus_session_bus_connect_address=unix:path=/tmp/dbus-sessao"
    ];
  };

  libxfce4util = meson {
    nome = "libxfce4util";
    origem =
      debian "libxfce4util" "4.21.2" "libx/libxfce4util/libxfce4util_4.21.2.orig.tar.xz"
        "e90eac6ae3def53947917bd31a404fbeb3287375259a824a4927c175d7858895";
    deps = [ gtk.glib ];
    inherit ferramentas;
    mesonFlags = [
      "-Dintrospection=false"
      "-Dvisibility=false"
    ];
  };

  xfconf = meson {
    nome = "xfconf";
    origem =
      debian "xfconf" "4.21.3" "x/xfconf/xfconf_4.21.3.orig.tar.xz"
        "5c318b0d1057cbf686d4d921e4edd3b72c9443f5e86fd8d8f9ca9c25e50f9fcd";
    deps = [ libxfce4util ];
    inherit ferramentas;
    postPatch = "sed -i 's/child_pid = fork()/child_pid = -1/' xfconfd/main.c";
    mesonFlags = [
      "-Dintrospection=false"
      "-Dvisibility=false"
      "-Dgsettings-backend=false"
      "-Dtests=false"
    ];
  };

  libxfce4ui = autotools {
    nome = "libxfce4ui";
    origem =
      debian "libxfce4ui" "4.20.3" "libx/libxfce4ui/libxfce4ui_4.20.3.orig.tar.bz2"
        "86cd6de5d2096887115dbe1e3fb1f678566f577f3393e6788f17e90eef91b620";
    deps = [
      xfconf
      gtk.gtk
    ];
    postPatch = ''
      # Sem fork() não há daemon(); o GLib ignora esta função de qualquer modo.
      sed -i 's/daemon (1, 0) == -1/FALSE/' libxfce4ui/xfce-spawn.c
      sed -i 's/\bxfce4-about\b//; s/\btests\b//' Makefile.in
      ${prender "libxfce4ui" "libxfce4ui/xfce-dialogs.c"}
    '';
    configureFlags = [
      "--enable-x11"
      "--disable-wayland"
      "--disable-libsm"
      "--disable-startup-notification"
      "--disable-glibtop"
      "--disable-epoxy"
      "--disable-gudev"
      "--disable-gladeui2"
      "--enable-introspection=no"
      "--enable-vala=no"
    ];
  };

  exo = autotools {
    nome = "exo";
    origem =
      debian "exo" "4.21.1" "e/exo/exo_4.21.1.orig.tar.bz2"
        "a96ae5dd41d27a039e8f83668803d21d6f303f842f7f03d789196b69f236c1e5";
    deps = [ libxfce4ui ];
    # Só a biblioteca.
    postPatch = "sed -i 's/\\bexo-desktop-item-edit\\b//; s/\\bexo-open\\b//; s/\\btests\\b//' Makefile.in";
  };

  garcon = autotools {
    nome = "garcon";
    origem =
      debian "garcon" "4.20.0" "g/garcon/garcon_4.20.0.orig.tar.bz2"
        "7fb8517c12309ca4ddf8b42c34bc0c315e38ea077b5442bfcc4509415feada8f";
    deps = [ libxfce4ui ];
    postPatch = "sed -i 's/\\btests\\b//' Makefile.in";
    configureFlags = [ "--enable-introspection=no" ];
  };

  display-info = meson {
    nome = "libdisplay-info";
    patches = [ ];
    postPatch = ''
      patchShebangs --build tool
      sed -i "s#/usr/share/hwdata/pnp.ids#${pkgs.hwdata}/share/hwdata/pnp.ids#;
        /^subdir('di-edid-decode')/d; /^subdir('test')/d; /link_args: symbols_flag/d" meson.build
    '';
  };

  libwnck = meson {
    nome = "libwnck";
    origem =
      debian "libwnck" "43.3" "libw/libwnck3/libwnck3_43.3.orig.tar.xz"
        "6af8ac41a8f067ade1d3caaed254a83423b5f61ad3f7a460fcacbac2e192bdf7";
    deps = [ gtk.gtk ];
    ferramentas = nativas;
    patches = [ ];
    postPatch = ''
      sed -i 's/^libwnck_lib = shared_library(/libwnck_lib = library(/' libwnck/meson.build
      ${prender "libwnck" "libwnck/xutils.c"}
    '';
    mesonFlags = [
      "-Dintrospection=disabled"
      "-Dinstall_tools=false"
    ];
  };

  libxfce4windowing = meson {
    nome = "libxfce4windowing";
    origem =
      debian "libxfce4windowing" "4.20.7" "libx/libxfce4windowing/libxfce4windowing_4.20.7.orig.tar.bz2"
        "01320b279648ab5b13263f8d260bc5958be599e1eaac77c4503598dfcf96c8bb";
    deps = [
      libwnck
      display-info
      x11.libxrandr
    ];
    inherit ferramentas;
    postPatch = "patchShebangs --build .";
    mesonFlags = [
      "-Dx11=enabled"
      "-Dintrospection=false"
      "-Dvisibility=false"
      "-Dtests=false"
    ];
  };

  libxinerama = x11.autotools {
    nome = "libxinerama";
    deps = [ x11.libxext ];
    configureFlags = [ "--enable-malloc0returnsnull" ];
  };

  xfwm4-bruto = meson {
    nome = "xfwm4";
    origem =
      debian "xfwm4" "4.21.0" "x/xfwm4/xfwm4_4.21.0.orig.tar.xz"
        "1624ff6b03ce67bbd60d992da7c64f3dffce439bdf0a8a61272e4a5f1abfbcd3";
    deps = [
      libxfce4windowing
      libxfce4ui
      libxinerama
    ];
    inherit ferramentas;
    postPatch = "sed -i \"/subdir('helper-dialog')/d; /subdir('settings-dialogs')/d\" meson.build";
    mesonFlags = [
      "-Dx11=enabled"
      "-Drender=enabled"
      "-Drandr=enabled"
    ];
    maxMemory = memoria;
  };

  painel-bruto = meson {
    nome = "xfce4-panel";
    origem =
      debian "xfce4-panel" "4.20.9" "x/xfce4-panel/xfce4-panel_4.20.9.orig.tar.bz2"
        "eb73df143602e8694c40b75bf7161427803d417b15e7503d894b6370c71b0421";
    deps = [
      garcon
      exo
      libxfce4windowing
    ];
    inherit ferramentas;
    patches = [ ./painel-embutido.patch ];
    postPatch = ''
      patchShebangs --build .
      cp ${./plugins-embutidos.h} panel/plugins-embutidos.h
      # Cada plugin vira biblioteca estática, com a entrada em nome próprio.
      for p in $(sed 's/PLUGIN (\(.*\))/\1/' ${./plugins-embutidos.h}); do
        sed -i "/^shared_module(/,/^)/{
          s/^shared_module(/plugin_$p = static_library(/
          s/^  c_args: \[/&'-Dxfce_panel_module_init=''${p}_module_init',/
          /^  install/d
        }" plugins/$p/meson.build
        grep -q "''${p}_module_init" plugins/$p/meson.build
        sed -i "/^executable(/,/^)/s/^  link_with: \[/&plugin_$p,/" panel/meson.build
      done
      # As telas de configuração citam este componente pelo nome.
      sed -i 's/^  gtk_init (&argc, &argv);/&\n  g_type_ensure (XFCE_TYPE_TITLED_DIALOG);/' panel/main.c
      grep -q XFCE_TYPE_TITLED_DIALOG panel/main.c
      # O painel por último: ele usa os plugins.
      sed -i "/^subdir('panel')/d; /^subdir('migrate')/d; /^subdir('wrapper')/d; s/^subdir('po')/subdir('panel')\n&/" meson.build
    '';
    mesonFlags = [
      "-Dx11=enabled"
      "-Dintrospection=false"
      "-Dvisibility=false"
    ];
    maxMemory = memoria;
  };

  xfdesktop-bruto = meson {
    nome = "xfdesktop";
    origem =
      debian "xfdesktop" "4.20.3" "x/xfdesktop4/xfdesktop4_4.20.3.orig.tar.bz2"
        "165a986bb2f6efa25a3829f01ab6e9e92fe1b82dad141844adc18eb05f8d5c38";
    deps = [
      garcon
      exo
      libxfce4windowing
    ];
    inherit ferramentas;
    postPatch = "sed -i \"/^subdir('settings')/d\" meson.build";
    mesonFlags = [
      "-Dx11=enabled"
      "-Ddesktop-menu=enabled"
      "-Dfile-icons=false"
      "-Dtests=false"
      # O gdk-pixbuf daqui não lê SVG.
      "-Ddefault-backdrop-filename=backgrounds/xfce/fundo.png"
    ];
    maxMemory = memoria;
  };

  # Tudo o que `apk add xfce4` instala.
  xfce4 = converter {
    nome = "xfce4";
    version = "4.20";
    revisao = "1";
    programas = [
      "${dbus}/bin/dbus-daemon"
      "${dbus}/bin/dbus-send"
      "${xfconf}/bin/xfconf-query"
      "$(find ${xfconf} -name xfconfd -type f)"
      "${xfwm4-bruto}/bin/xfwm4"
      "${painel-bruto}/bin/xfce4-panel"
      "${xfdesktop-bruto}/bin/xfdesktop"
    ];
    ferramentas = [ pkgs.librsvg ];
    depends = [ "gtk-dados" ];
    dados = ''
      copiar() { [ ! -d "$1" ] || { mkdir -p "$2"; cp -r --no-preserve=mode "$1/." "$2/"; }; }
      copiar ${xfwm4-bruto}/share/themes $out/share/themes
      copiar ${xfwm4-bruto}/share/xfwm4 $out/share/xfwm4
      copiar ${painel-bruto}/share/xfce4 $out/share/xfce4
      copiar ${garcon}/share/desktop-directories $out/share/desktop-directories
      copiar ${garcon}/etc/xdg $out/etc/xdg
      copiar ${libxfce4ui}/etc/xdg $out/etc/xdg
      for p in ${xfwm4-bruto} ${painel-bruto} ${xfdesktop-bruto} ${garcon} ${libxfce4ui}; do
        copiar $p/share/icons/hicolor $out/share/icons/hicolor
      done
      rm -f $out/share/icons/hicolor/{index.theme,icon-theme.cache}
      copiar ${pkgs.adwaita-icon-theme-legacy}/share/icons/AdwaitaLegacy $out/share/icons/AdwaitaLegacy
      mkdir -p $out/share/backgrounds/xfce $out/share/applications $out/etc/gtk-3.0
      rsvg-convert -w 1920 ${xfdesktop-bruto}/share/backgrounds/xfce/xfce-x.svg \
        -o $out/share/backgrounds/xfce/fundo.png
      cp ${./terminal.desktop} $out/share/applications/terminal.desktop
      install -Dm755 ${./exo-open} $out/bin/exo-open
      install -Dm755 ${./xfce4-session-logout} $out/bin/xfce4-session-logout
      cp ${./xfce4-session-logout.desktop} $out/share/applications/xfce4-session-logout.desktop
      cp ${./settings.ini} $out/etc/gtk-3.0/settings.ini
      cp ${./dbus-sessao.conf} $out/share/xfce4/dbus-sessao.conf
      install -Dm644 ${./xfce4-panel.xml} $out/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml
      install -Dm755 ${./sessao-xfce} $out/bin/sessao-xfce
      du -sh $out/share/* $out/etc
    '';
  };
}
