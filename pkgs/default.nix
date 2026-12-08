{
  pkgs,
  inputs,
  self ? null,
  system ? pkgs.stdenv.hostPlatform.system,
}:
let
  inherit (pkgs) lib;
  packageDirs = lib.filterAttrs (
    name: type: type == "directory" && builtins.pathExists (./. + "/${name}/default.nix")
  ) (builtins.readDir ./.);
  merge = accumulated: package: {
    packages = accumulated.packages // (package.packages or { });
    checks = accumulated.checks // (package.checks or { });
    lib = accumulated.lib // (package.lib or { });
  };
in
{
  metadata = import ./metadata.nix;
}
//
  lib.foldl' merge
    {
      packages = { };
      checks = { };
      lib = { };
    }
    (
      lib.mapAttrsToList (
        name: _:
        builtins.addErrorContext "while evaluating package ${name}" (
          pkgs.callPackage (./. + "/${name}") {
            inherit inputs self system;
          }
        )
      ) packageDirs
    )
