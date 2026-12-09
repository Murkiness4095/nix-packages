{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  pname = "meatshell";
  inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
  homepage = "https://github.com/yituorou/meatshell";
  artifacts = {
    x86_64-linux = "${pname}-v${version}-linux-x86_64.tar.gz";
    aarch64-linux = "${pname}-v${version}-linux-aarch64.tar.gz";
  };
  src = pkgs.fetchurl {
    url = "${homepage}/releases/download/v${version}/${artifacts.${system}}";
    hash = hashes.${system};
  };

  pkg = pkgs.stdenv.mkDerivation {
    inherit pname version src;

    nativeBuildInputs = [ pkgs.autoPatchelfHook ];

    # ELF NEEDED: libudev / libz / libfontconfig / libfreetype / libexpat /
    #             libpng / libbz2 / brotli / libgcc_s / libm / libc
    buildInputs = [
      pkgs.brotli
      pkgs.bzip2
      pkgs.expat
      pkgs.fontconfig
      pkgs.freetype
      pkgs.libpng
      pkgs.stdenv.cc.cc.lib
      pkgs.udev
      pkgs.zlib
    ];

    # Slint/winit 在运行时 dlopen 这些库，autoPatchelfHook 只能处理 NEEDED 项。
    runtimeDependencies = [
      pkgs.libglvnd
      pkgs.libx11
      pkgs.libxcursor
      pkgs.libxi
      pkgs.libxkbcommon
      pkgs.libxrender
      pkgs.wayland
    ];

    dontStrip = true;

    installPhase = ''
      runHook preInstall

      install -Dm755 meatshell "$out/bin/meatshell"
      install -Dm644 meatshell.desktop \
        "$out/share/applications/meatshell.desktop"
      install -Dm644 icon@512.png \
        "$out/share/icons/hicolor/512x512/apps/meatshell.png"
      install -Dm644 THIRD_PARTY_NOTICES.md \
        "$out/share/doc/${pname}/THIRD_PARTY_NOTICES.md"
      install -Dm644 README.md "$out/share/doc/${pname}/README.md"

      runHook postInstall
    '';

    meta = {
      description = "Lightweight Rust + Slint SSH/SFTP client";
      inherit homepage;
      license = with lib.licenses; [
        mit
        asl20
      ];
      mainProgram = pname;
      platforms = builtins.attrNames artifacts;
      sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    };
  };
in
lib.optionalAttrs (builtins.hasAttr system artifacts) {
  packages.${pname} = pkg;
}
