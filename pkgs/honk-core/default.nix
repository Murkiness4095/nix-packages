{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
lib.optionalAttrs
  (builtins.elem system [
    "x86_64-linux"
    "aarch64-linux"
  ])
  {
    packages.honk-core =
      let
        rustLibVendorSrc = pkgs.symlinkJoin {
          name = "rust-lib-vendor-src";
          paths = [ (pkgs.rustPlatform.rustLibSrc + /vendor) ];
        };
      in
      pkgs.callPackage ./package.nix { inherit rustLibVendorSrc; };
  }
