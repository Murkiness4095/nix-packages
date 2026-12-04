{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      pname = "dux-edit";
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
      homepage = "https://github.com/duxlabs-dev/dux-edit";
      assets = {
        x86_64-linux = {
          name = "dux-edit-linux-amd64.tar.gz";
          hash = hashes.amd64;
        };
        aarch64-linux = {
          name = "dux-edit-linux-arm64.tar.gz";
          hash = hashes.arm64;
        };
      };
      asset = assets.${system};

      qtBaseSrc = pkgs.fetchFromGitHub {
        owner = "duxlabs-dev";
        repo = "dux-qt-base";
        tag = "v0.4.75";
        hash = "sha256-Qw9Bq2wvHm9avPg/DOFlAi5w12wpe0rfq6307LZf72k=";
      };

      duxQtBase =
        (pkgs.callPackage "${qtBaseSrc}/default.nix" {
          gitRev = "v0.4.75";
        }).overrideAttrs
          (_: {
            src = qtBaseSrc;
          });
    in
    lib.mkIf (builtins.hasAttr system assets) {
      packages.${pname} = pkgs.stdenvNoCC.mkDerivation {
        inherit pname version;
        src = pkgs.fetchurl {
          url = "${homepage}/releases/download/v${version}/${asset.name}";
          inherit (asset) hash;
        };
        sourceRoot = ".";
        nativeBuildInputs = [
          pkgs.autoPatchelfHook
          pkgs.makeWrapper
          pkgs.qt6.wrapQtAppsHook
        ];
        buildInputs = [
          pkgs.qt6.qtbase
          pkgs.qt6.qtdeclarative
          pkgs.qt6.qtwayland
        ];
        installPhase = ''
          runHook preInstall
          install -Dm755 ${lib.removeSuffix ".tar.gz" asset.name} "$out/bin/dux-edit"
          wrapProgram "$out/bin/dux-edit" \
            --prefix LD_LIBRARY_PATH : "${duxQtBase}/lib"
          runHook postInstall
        '';
        meta = {
          description = "Terminal text editor from duxlabs-dev";
          inherit homepage;
          license = lib.licenses.mit;
          sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
          mainProgram = pname;
          platforms = builtins.attrNames assets;
          maintainers = [ ];
        };
      };
    };
}
