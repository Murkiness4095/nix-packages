# UotanToolboxNT — Android & OpenHarmony toolbox
# https://github.com/Uotan-Dev/UotanToolboxNT
{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  pname = "uotan-toolbox";
  sources = lib.importJSON ./sources.json;
  inherit (sources) version;

  assets = {
    x86_64-linux = {
      asset = "UotanToolbox_Linux_x64_${version}.AppImage";
      hash = sources.hashes.x86_64-linux;
    };
    aarch64-linux = {
      asset = "UotanToolbox_Linux_arm64_${version}.AppImage";
      hash = sources.hashes.aarch64-linux;
    };
    aarch64-darwin = {
      asset = "UotanToolbox_macOS_arm64_${version}.zip";
      hash = sources.hashes.aarch64-darwin;
    };
  };

  meta = {
    description = "Modern Android & OpenHarmony toolbox";
    homepage = "https://github.com/Uotan-Dev/UotanToolboxNT";
    license = lib.licenses.gpl3Plus;
    mainProgram = pname;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };

  src = pkgs.fetchurl {
    url = "https://github.com/Uotan-Dev/UotanToolboxNT/releases/download/${version}/${assets.${system}.asset}";
    inherit (assets.${system}) hash;
    name = assets.${system}.asset;
  };

  linuxPackage = pkgs.appimageTools.wrapType2 {
    inherit
      pname
      version
      src
      meta
      ;
    extraPkgs =
      pkgs: with pkgs; [
        icu
        libx11
        libice
        libsm
        fontconfig
        freetype
        zlib
        openssl
        dejavu_fonts
        liberation_ttf
      ];
  };

  darwinPackage = pkgs.stdenvNoCC.mkDerivation {
    inherit
      pname
      version
      meta
      src
      ;
    nativeBuildInputs = [
      pkgs.unzip
      pkgs.makeWrapper
    ];
    sourceRoot = ".";
    installPhase = ''
      runHook preInstall
      mkdir -p $out/Applications $out/bin
      cp -R UotanToolbox.app $out/Applications/
      makeWrapper $out/Applications/UotanToolbox.app/Contents/MacOS/UotanToolbox $out/bin/${pname}
      runHook postInstall
    '';
    # The zip ships a signed bundle; fixup would rewrite its metadata.
    dontFixup = true;
  };
in
lib.optionalAttrs (builtins.hasAttr system assets) {
  packages.${pname} = if pkgs.stdenv.hostPlatform.isDarwin then darwinPackage else linuxPackage;
}
