{ inputs, lib, ... }:
{
  perSystem =
    { system, ... }:
    let
      pkgs = import inputs.nixpkgs { inherit system; };
      pname = "brave-origin";
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
      baseUrl = "https://github.com/brave/brave-browser/releases/download/v${version}";
      archives = {
        x86_64-linux = {
          url = "${baseUrl}/brave-origin_${version}_amd64.deb";
          hash = hashes.amd64;
        };
        aarch64-linux = {
          url = "${baseUrl}/brave-origin_${version}_arm64.deb";
          hash = hashes.arm64;
        };
        aarch64-darwin = {
          url = "${baseUrl}/Brave-Origin-arm64.dmg";
          hash = hashes.dmg;
        };
      };
      # Share nixpkgs' platform-specific binary installation and wrapper.
      makeBrave = import (pkgs.path + "/pkgs/applications/networking/browsers/brave/make-brave.nix");
    in
    lib.mkIf (builtins.hasAttr system archives) {
      packages.brave-origin = pkgs.callPackage (makeBrave {
        inherit pname version archives;
        flavor = "origin";
        optStem = pname;
        fileStem = pname;
        appIdStem = "com.brave.Origin";
        darwinStem = "Brave Origin";
        changelogFile = "CHANGELOG_DESKTOP_ORIGIN.md";
        homepage = "https://brave.com/origin/";
        innerBinary = "brave";
      }) { };
    };
}
