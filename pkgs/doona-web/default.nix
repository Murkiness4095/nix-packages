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
    packages.doona-web = pkgs.callPackage ./package.nix { };
  }
