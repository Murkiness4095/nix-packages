{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  pname = "shotori";
  inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
  homepage = "https://github.com/shotori-screenshot/shotori";
  artifacts = {
    x86_64-linux = "${pname}-v${version}-x86_64.tar.gz";
    aarch64-linux = "${pname}-v${version}-aarch64.tar.gz";
  };
  src = pkgs.fetchurl {
    url = "${homepage}/releases/download/v${version}/${artifacts.${system}}";
    hash = hashes.${system};
  };

  pkg = pkgs.stdenv.mkDerivation {
    inherit pname version src;

    sourceRoot = ".";

    nativeBuildInputs = [ pkgs.autoPatchelfHook ];

    # ELF NEEDED: libstdc++ / libgcc_s / libxcb / libxkbcommon /
    #             libxkbcommon-x11 / libfreetype / libm / libc
    # 运行时还会 dlopen Wayland、EGL 与 Vulkan，autoPatchelfHook 只处理
    # NEEDED 项，所以这三者单独放进 runtimeDependencies 写进 RPATH。
    runtimeDependencies = [
      pkgs.libglvnd
      pkgs.vulkan-loader
      pkgs.wayland
    ];

    buildInputs = [
      pkgs.libxcb
      pkgs.libxkbcommon
      pkgs.freetype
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

    meta = {
      description = "Wayland-first screenshot tool with annotation, OCR, QR scanning and pinning";
      inherit homepage;
      license = lib.licenses.mit;
      mainProgram = pname;
      platforms = builtins.attrNames artifacts;
      sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    };
  };
in
lib.optionalAttrs (builtins.hasAttr system artifacts) {
  packages.${pname} = pkg;
}
