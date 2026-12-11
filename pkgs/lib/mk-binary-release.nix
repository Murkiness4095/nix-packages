{
  lib,
  pkgs,
  system,
  pname,
  sourcesFile,
  platforms,
  meta,
  url ? null,
}:
let
  metadata = import ../metadata.nix;
  sources = builtins.fromJSON (builtins.readFile sourcesFile);
  platformKeys = if builtins.isList platforms then lib.genAttrs platforms (key: key) else platforms;
  asset =
    key:
    builtins.replaceStrings [ "{version}" ] [ sources.version ] metadata.${pname}.updates.assets.${key};
  assetUrl =
    { version, asset }:
    if url != null then
      url { inherit version asset; }
    else
      "https://github.com/${metadata.${pname}.updates.github}/releases/download/v${version}/${asset}";
in
{
  inherit pname;
  inherit (sources) version;
  platforms = builtins.attrNames platformKeys;
  enabled = builtins.hasAttr system platformKeys;
  src = pkgs.fetchurl {
    url = assetUrl {
      version = sources.version;
      asset = asset platformKeys.${system};
    };
    hash = sources.hashes.${platformKeys.${system}};
  };
  meta = meta // {
    platforms = builtins.attrNames platformKeys;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
