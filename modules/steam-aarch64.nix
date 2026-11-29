{ inputs, self, ... }:
{
  flake.nixosModules.steam-aarch64 =
    { lib, pkgs, ... }:
    {
      imports = [ (inputs.steam-aarch64-source + "/module.nix") ];
      programs.steam-aarch64.package =
        lib.mkDefault
          self.packages.${pkgs.stdenv.hostPlatform.system}.steam-aarch64;
    };
}
