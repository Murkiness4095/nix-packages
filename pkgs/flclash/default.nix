{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf
      (builtins.elem system [
        "x86_64-linux"
        "aarch64-linux"
      ])
      {
        packages.flclash = pkgs.callPackage ./package.nix { };
      };
}
