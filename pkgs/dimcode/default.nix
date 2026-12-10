# dimcode - the DimAgent CLI and app-server from arcships/dim.
# Upstream publishes native archives with SHA-256 sums; Kephal discovers this
# binary as "dimcode" and starts it as `dimcode app-server`.
{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  sources = builtins.fromJSON (builtins.readFile ./sources.json);
  inherit (sources) version;
  platforms = [ "x86_64-linux" ];
  src = pkgs.fetchurl {
    url = "https://github.com/arcships/dim/releases/download/v${sources.version}/dimcode-linux-x64-${sources.version}.tar.gz";
    hash = sources.hashes.x86_64-linux;
  };
in
lib.optionalAttrs (builtins.elem system platforms) {
  packages.dimcode = pkgs.stdenv.mkDerivation {
    pname = "dimcode";
    inherit version src;

    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib ];

    sourceRoot = "dimcode-linux-x64";

    installPhase = ''
      runHook preInstall

      mkdir -p $out/bin $out/plugins
      cp -r bin/. $out/bin/
      cp -r plugins/. $out/plugins/
      cp default-plugins.json $out/

      install -Dm644 LICENSE $out/share/licenses/dimcode/LICENSE
      install -Dm644 NOTICE $out/share/licenses/dimcode/NOTICE
      cp -r licenses/. $out/share/licenses/dimcode/

      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      test -x $out/bin/dimcode
      test -x $out/bin/dim-sharing
      test -x $out/bin/dim-terminal-transport
      test -s $out/default-plugins.json
      $out/bin/dimcode --version | grep -F '${sources.version}'
      help=$($out/bin/dimcode app-server --help 2>&1 || true)
      printf '%s' "$help" | grep -F 'dim-app-server'
      runHook postInstallCheck
    '';

    meta = {
      description = "DimAgent CLI and app-server for the Kephal Dim runtime";
      homepage = "https://github.com/arcships/dim";
      license = lib.licenses.mit;
      mainProgram = "dimcode";
      platforms = platforms;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };
}
