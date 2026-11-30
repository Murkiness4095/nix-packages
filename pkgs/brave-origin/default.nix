{ inputs, lib, ... }:
{
  perSystem =
    { system, ... }:
    let
      pkgs = import inputs.nixpkgs { inherit system; };
      pname = "brave-origin";
      version = "1.100.59";
      baseUrl = "https://github.com/brave/brave-browser/releases/download/v${version}";
      hashes = {
        amd64 = "sha256-zjilCvw0Sa6cMFEAYIxqurGjDIX3UZFRh718Y0src28=";
        arm64 = "sha256-0u3zBXfGpoCZp8+olu65Fe6vFjEH92L+JbeK7TDsP58=";
        dmg = "sha256-AIfiZSRhR6jY/UbciAzweRK1j/y/N1CQrNpAQnbxV3k=";
      };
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
