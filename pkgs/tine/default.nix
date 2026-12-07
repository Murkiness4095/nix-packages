{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      pname = "tine";
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
      homepage = "https://tine.page";
      artifacts = {
        x86_64-linux = "Tine_${version}_amd64.AppImage";
        aarch64-linux = "Tine_${version}_aarch64.AppImage";
        aarch64-darwin = "Tine_${version}_universal.dmg";
      };
      src = pkgs.fetchurl {
        url = "https://github.com/martinkoutecky/tine/releases/download/v${version}/${artifacts.${system}}";
        hash = hashes.${system};
      };
      meta = {
        description = "Fast, local-first Logseq-compatible outliner";
        inherit homepage;
        license = lib.licenses.agpl3Only;
        platforms = builtins.attrNames artifacts;
        mainProgram = pname;
        sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
      };
    in
    lib.mkIf (builtins.hasAttr system artifacts) {
      packages.tine =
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
    };
}
