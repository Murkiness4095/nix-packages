# SereinGram — Telegram Desktop fork (https://github.com/eltavine/SereinGram)
# Nightly binaries. Telegram API credentials are baked into the upstream
# Nightly build; the project has not configured its own yet, so the Nightly
# uses Telegram Desktop's public test credentials and login may be limited
# or fail until upstream configures SereinGram credentials.
{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  version = "nightly";
  pname = "sereingram";

  assets = {
    x86_64-linux = {
      asset = "SereinGram-linux-x86_64.AppImage";
      url = "https://github.com/eltavine/SereinGram/releases/download/nightly/SereinGram-linux-x86_64.AppImage";
      hash = "sha256-JPoAgjxYjqYnyBIEk+1tVsjuZhK8nwYfS15+F6pMCrU=";
    };
    aarch64-linux = {
      asset = "SereinGram-linux-arm64.AppImage";
      url = "https://github.com/eltavine/SereinGram/releases/download/nightly/SereinGram-linux-arm64.AppImage";
      hash = "sha256-8ldYw568Sv+HRw22EOg5vpISqKOREQhBx3+eu5Dim0Y=";
    };
    aarch64-darwin = {
      asset = "SereinGram-macos-arm64.dmg";
      url = "https://github.com/eltavine/SereinGram/releases/download/nightly/SereinGram-macos-arm64.dmg";
      hash = "sha256-8luO79ZMsyBXTs/25o3tvq/WGZBV/2J2E6k3nfwP9FE=";
    };
  };

  meta = {
    description = "SereinGram — feature-rich Telegram client based on Telegram Desktop";
    homepage = "https://github.com/eltavine/SereinGram";
    license = lib.licenses.gpl3Plus;
    mainProgram = pname;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };

  src = pkgs.fetchurl {
    url = assets.${system}.url;
    hash = assets.${system}.hash;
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
        libpulseaudio
        libGL
        vulkan-loader
        libxkbcommon
        wayland
        mesa
        qt6.qtwayland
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
      pkgs.makeWrapper
      pkgs._7zz
    ];
    sourceRoot = ".";
    # The macOS DMG is APFS; undmg only reads HFS. 7zz extracts APFS images
    # without needing hdiutil, which the Darwin sandbox does not provide.
    unpackPhase = ''
      runHook preUnpack
      ${pkgs._7zz}/bin/7zz x $src -o. -y -bso0 -bsp0
      runHook postUnpack
    '';
    installPhase = ''
      runHook preInstall
      mkdir -p $out/Applications $out/bin
      cp -R SereinGram.app $out/Applications/
      makeWrapper $out/Applications/SereinGram.app/Contents/MacOS/SereinGram $out/bin/${pname}
      runHook postInstall
    '';
    # The DMG ships a signed bundle; fixup would rewrite its metadata.
    dontFixup = true;
  };
in
lib.optionalAttrs (builtins.hasAttr system assets) {
  packages.${pname} = if pkgs.stdenv.hostPlatform.isDarwin then darwinPackage else linuxPackage;
}
