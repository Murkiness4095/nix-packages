{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  pname = "libreoffice";
  inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;

  # 官方 stable 目录里的产品版本带 build id（26.8.3 目录内是 26.8.3.1），
  # 安装前缀只取 major.minor。
  product = "${pname}${lib.versions.majorMinor version}";

  # 上游只提供 Linux DEB（x86-64 与 aarch64）、macOS 和 Windows 包。
  artifacts = {
    x86_64-linux = {
      arch = "x86_64";
      file = "LibreOffice_${version}_Linux_x86-64_deb.tar.gz";
    };
    aarch64-linux = {
      arch = "aarch64";
      file = "LibreOffice_${version}_Linux_aarch64_deb.tar.gz";
    };
  };

  artifactPath = "libreoffice/stable/${version}/deb/${artifacts.${system}.arch}/${artifacts.${system}.file}";
  src = pkgs.fetchurl {
    urls = [
      "https://download.documentfoundation.org/${artifactPath}"
      "https://mirror.fcix.net/tdf/${artifactPath}"
      "https://mirror1.cs-georgetown.net/tdf/${artifactPath}"
    ];
    # Switch mirrors sooner when a server repeatedly drops a large transfer.
    curlOptsList = [
      "--retry"
      "1"
      "--speed-limit"
      "1024"
      "--speed-time"
      "30"
    ];
    hash = hashes.${system};
  };

  runtimeLibs = with pkgs; [
    atk
    avahi
    cairo
    cups
    dbus
    e2fsprogs
    fontconfig
    freetype
    gdk-pixbuf
    glib
    graphene
    gtk3
    gtk4
    harfbuzz
    krb5
    libglvnd
    libxkbcommon
    nspr
    nss
    pango
    qt6.qtbase
    qt6.qtmultimedia
    util-linux
    vulkan-loader
    wayland
    libice
    libsm
    libx11
    libxcb
    libxext
    libxinerama
    libxrandr
    libxrender
    zlib
  ];

  gstPlugins = with pkgs.gst_all_1; [
    gstreamer
    gst-plugins-base
    gst-plugins-good
    gst-libav
  ];

  pkg = pkgs.stdenv.mkDerivation {
    inherit pname version src;

    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.dpkg
      pkgs.makeWrapper
    ];

    buildInputs = runtimeLibs ++ gstPlugins ++ [ pkgs.stdenv.cc.cc.lib ];

    # officebean 只有在启用用户提供的 JVM 时才加载 AWT；JVM 不在本包闭包里。
    autoPatchelfIgnoreMissingDeps = [ "libjawt.so" ];

    # 上游 ELF 已 strip，重复处理只会增加构建时间和产物体积。
    dontStrip = true;

    # 自有 makeWrapper 入口；Qt 只被插件 dlopen，不需要 Qt 包装钩子。
    dontWrapQtApps = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out"
      for deb in DEBS/*.deb; do
        # KF5 已不在当前 nixpkgs 中；去掉 KDE 集成，LibreOffice 会回退到 GTK。
        case "$deb" in
          *-kde-integration_*.deb) continue ;;
        esac
        dpkg-deb --extract "$deb" "$out"
      done
      chmod -R u+w "$out"

      # deb 把资源放在 usr/share，Nix 需要顶层的 share。
      mkdir -p "$out/share"
      cp -a "$out/usr/share/." "$out/share/"
      rm -rf "$out/usr"

      # deb 里的桌面项是指向 /opt 的绝对符号链接，在 store 中无效。
      # 重新生成不带版本号的稳定文件名，metadata 不必随每次更新改动。
      rm -f "$out/share/applications/"*.desktop
      mkdir -p "$out/share/applications"
      for app in base calc draw impress math startcenter writer xsltfilter; do
        sed "s|^Exec=${product}|Exec=$out/bin/libreoffice|" \
          "$out/opt/${product}/share/xdg/$app.desktop" \
          > "$out/share/applications/libreoffice-$app.desktop"
      done

      makeWrapper "$out/opt/${product}/program/soffice" "$out/bin/libreoffice" \
        --prefix PATH : ${
          lib.makeBinPath [
            pkgs.bash
            pkgs.coreutils
            pkgs.gnugrep
          ]
        } \
        --set GDK_PIXBUF_MODULE_FILE "${pkgs.librsvg}/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache" \
        --prefix GIO_EXTRA_MODULES : "${pkgs.dconf.lib}/lib/gio/modules" \
        --prefix XDG_DATA_DIRS : "$out/share" \
        --prefix XDG_DATA_DIRS : "${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}" \
        --prefix XDG_DATA_DIRS : "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}" \
        --prefix XDG_DATA_DIRS : "${pkgs.hicolor-icon-theme}/share" \
        --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : "${lib.makeSearchPath "lib/gstreamer-1.0" gstPlugins}"

      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      HOME="$TMPDIR" "$out/bin/libreoffice" --version | grep -F "${version}"
      runHook postInstallCheck
    '';

    meta = {
      description = "Free office suite, from the official Document Foundation packages";
      homepage = "https://www.libreoffice.org";
      license = lib.licenses.mpl20;
      mainProgram = "libreoffice";
      sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    };
  };
in
lib.optionalAttrs (builtins.hasAttr system artifacts) {
  packages.libreoffice = pkg;
}
