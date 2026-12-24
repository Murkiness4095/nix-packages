{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  fetchPnpmDeps,
  pnpmConfigHook,
  pnpmBuildHook,
  pnpm_11,
  nodejs,
  nix-update-script,
}:
let
  pnpm = pnpm_11;
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "doona-web";
  version = "0.1.0-rc.10";

  src = fetchFromGitHub {
    owner = "Zakkaus";
    repo = "doona";
    tag = "v${finalAttrs.version}";
    hash = "sha256-eZWwUCjBFUVgKNNFYPEsgIHav6oj6FQyM7xb9X/579s=";
  };

  __structuredAttrs = true;
  strictDeps = true;

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs)
      pname
      version
      src
      ;
    inherit pnpm;
    fetcherVersion = 4;
    hash = "sha256-5e1gjFTH5vEwiUrv7ZzZnPuHSF+T7tzRR/2w51tXAmk=";
  };

  nativeBuildInputs = [
    pnpmConfigHook
    pnpmBuildHook
    pnpm
    nodejs
  ];

  pnpmBuildScript = "build";

  installPhase = ''
    runHook preInstall

    mkdir -p $out
    cp -r dist/. $out/
    rm -rf $out/.vite

    runHook postInstall
  '';

  passthru.updateScript = nix-update-script {
    extraArgs = [
      "--use-github-releases"
      "--version=unstable"
    ];
  };

  meta = {
    description = "Web UI for the daeuniverse engines";
    homepage = "https://github.com/Zakkaus/doona";
    license = with lib.licenses; [
      gpl3Only
      bsd0
      asl20
      bsd3
      isc
      mit
      cc-by-30
      cc-by-40
      cc-by-sa-40
      cc0
      ofl
    ];
    sourceProvenance = with lib.sourceTypes; [ fromSource ];
    maintainers = [ ];
  };
})
