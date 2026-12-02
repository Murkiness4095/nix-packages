{
  description = "Nix packages repository";

  nixConfig = {
    extra-substituters = [ "https://nix-packages.cachix.org" ];
    extra-trusted-public-keys = [
      "nix-packages.cachix.org-1:Mx8MBa+WI8CVVfbGr2MArBvR6ZYkiuoRjmuwMR5nkAk="
    ];
  };

  inputs = {
    droidloom-source = {
      url = "tarball+https://github.com/denialwm/droidloom/releases/download/packages/droidloom-source-0.1.0-56.tar.gz";
      flake = false;
    };
    denial-source = {
      url = "github:denialwm/denial/v0.6.12";
      flake = false;
    };
    flake-compat.url = "https://git.lix.systems/lix-project/flake-compat/archive/main.tar.gz";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    nix-github-actions = {
      url = "github:nix-community/nix-github-actions";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpak = {
      url = "github:nixpak/nixpak/3b061c82f9ccb99973154ffced2391535da7b66b";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    nvfetcher = {
      url = "github:berberman/nvfetcher/0.8.1";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-compat.follows = "";
    };
    steam-aarch64-source = {
      url = "github:kossLAN/steam-aarch64-nix/4a76a87366a519ca4fa7a5c00a9b419ee367c3cd";
      flake = false;
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } ./flake;
}
