{
  imports = [
    ./library.nix
    ./module-checks.nix
    ./pre-commit.nix
    ./runtime-checks.nix
    ./systems.nix
    ./treefmt.nix
    ../modules/flake-module.nix
    ../nixpak
    ../pkgs/flake-module.nix
  ];
}
