{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  homepage = "https://tine.page";
  release = import ../lib/mk-binary-release.nix {
    inherit lib pkgs system;
    pname = "tine";
    sourcesFile = ./sources.json;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    meta = {
      description = "Fast, local-first Logseq-compatible outliner";
      inherit homepage;
      license = lib.licenses.agpl3Only;
      mainProgram = "tine";
    };
  };
  inherit (release)
    pname
    version
    src
    meta
    ;
in
lib.optionalAttrs release.enabled {
  packages.${pname} =
    if pkgs.stdenv.hostPlatform.isDarwin then
      pkgs.stdenv.mkDerivation {
        inherit
          pname
          version
          src
          meta
          ;

        sourceRoot = ".";

        nativeBuildInputs = [
          pkgs.undmg
          pkgs.makeWrapper
        ];

        # fixup 会破坏 .app 的代码签名
        dontFixup = true;

        installPhase = ''
          runHook preInstall

          app=$(find . -maxdepth 3 -type d -name 'Tine.app' | head -n 1)
          test -n "$app"
          mkdir -p $out/Applications
          mv "$app" $out/Applications/

          makeWrapper $out/Applications/Tine.app/Contents/MacOS/${pname} $out/bin/${pname}

          runHook postInstall
        '';
      }
    else
      let
        appimageContents = pkgs.appimageTools.extract {
          inherit pname version src;
        };
      in
      pkgs.appimageTools.wrapAppImage {
        inherit
          pname
          version
          meta
          ;

        contents = appimageContents;

        extraInstallCommands = ''
          install -m 444 -D ${appimageContents}/usr/share/applications/Tine.desktop \
            $out/share/applications/Tine.desktop
          install -m 444 -D ${appimageContents}/Tine.png \
            $out/share/icons/hicolor/256x256/apps/tine.png
        '';
      };
}
