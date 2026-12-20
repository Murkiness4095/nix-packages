{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  homepage = "https://github.com/shotori-screenshot/shotori";
  release = import ../lib/mk-binary-release.nix {
    inherit lib pkgs system;
    pname = "shotori";
    sourcesFile = ./sources.json;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    meta = {
      description = "Wayland-first screenshot tool with annotation, OCR, QR scanning and pinning";
      inherit homepage;
      license = lib.licenses.mit;
      mainProgram = "shotori";
    };
  };
  inherit (release)
    pname
    version
    src
    meta
    ;

  pkg = pkgs.stdenv.mkDerivation {
    inherit pname version src;

    sourceRoot = ".";

    nativeBuildInputs = [ pkgs.autoPatchelfHook ];

    # ELF NEEDED: libstdc++ / libgcc_s / libxcb / libxkbcommon /
    #             libxkbcommon-x11 / libfreetype / libgtk-4 / libgraphene-1.0 /
    #             libpangocairo / libpango / libcairo / libglib / libgio /
    #             libgobject / libm / libc
    # 运行时还会 dlopen Wayland、EGL 与 Vulkan，autoPatchelfHook 只处理
    # NEEDED 项，所以这三者单独放进 runtimeDependencies 写进 RPATH。
    runtimeDependencies = [
      pkgs.libglvnd
      pkgs.vulkan-loader
      pkgs.wayland
    ];

    buildInputs = [
      pkgs.cairo
      pkgs.glib
      pkgs.graphene
      pkgs.gtk4
      pkgs.gtk4-layer-shell
      pkgs.libxcb
      pkgs.libxkbcommon
      pkgs.freetype
      pkgs.pango
      pkgs.stdenv.cc.cc.lib
    ];

    dontStrip = true;

    installPhase = ''
      runHook preInstall

      install -Dm755 shotori "$out/bin/shotori"
      install -Dm644 LICENSE "$out/share/licenses/${pname}/LICENSE"
      install -Dm644 assets/shotori.desktop \
        "$out/share/applications/shotori.desktop"
      install -Dm644 assets/app/shotori.svg \
        "$out/share/icons/hicolor/scalable/apps/shotori.svg"
      for icon in assets/app/shotori-*.png; do
        size="''${icon##*/shotori-}"
        size="''${size%.png}"
        install -Dm644 "$icon" \
          "$out/share/icons/hicolor/''${size}x''${size}/apps/shotori.png"
      done

      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      "$out/bin/shotori" --version | grep -F "${version}"
      runHook postInstallCheck
    '';

    inherit meta;
  };
in
lib.optionalAttrs release.enabled {
  packages.shotori = pkg;
}
