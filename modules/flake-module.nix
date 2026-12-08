{ inputs, ... }:
let
  modules = import ./module-list.nix { inherit inputs; };
in
{
  flake.nixosModules = modules // {
    imports = builtins.attrValues modules;
  };
}
