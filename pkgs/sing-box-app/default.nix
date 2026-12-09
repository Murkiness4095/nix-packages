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
    "aarch64-darwin"
  ])
  {
    packages.sing-box-app = pkgs.callPackage ./package.nix { };
  }
