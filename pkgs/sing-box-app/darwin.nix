{
  pname,
  meta,
  lib,
  fetchurl,
  stdenvNoCC,
  cpio,
  makeBinaryWrapper,
  pbzx,
  xar,
}:
let
  inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
in
stdenvNoCC.mkDerivation (finalAttrs: {
  inherit pname version;

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchurl {
    url = "https://github.com/SagerNet/sing-box/releases/download/v${finalAttrs.version}/SFM-${finalAttrs.version}-Universal.pkg";
    hash = hashes.aarch64-darwin;
  };

  nativeBuildInputs = [
    cpio
    makeBinaryWrapper
    pbzx
    xar
  ];

  unpackPhase = ''
    runHook preUnpack

    xar -xf $src component-universal.pkg/Payload
    pbzx -n component-universal.pkg/Payload | cpio -i

    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/Applications
    cp -r SFM.app $out/Applications

    makeWrapper $out/Applications/SFM.app/Contents/MacOS/SFM $out/bin/sing-box-app

    runHook postInstall
  '';

  meta = meta // {
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
})
