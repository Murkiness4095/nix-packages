{
  description = "Nix packages repository";

  nixConfig = {
    extra-substituters = [ "https://nix-packages.cachix.org" ];
    extra-trusted-public-keys = [
      "nix-packages.cachix.org-1:Mx8MBa+WI8CVVfbGr2MArBvR6ZYkiuoRjmuwMR5nkAk="
    ];
  };

  inputs = {
    denial = {
      url = "github:denialwm/denial/ffdf3ffcdad38e533ae99e55d0afa54c90915ef9";
    };
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    nixpak = {
      url = "github:nixpak/nixpak/96ed60e76e8f78fffc5a3e9db1309a92f72c1615";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    pre-commit-hooks = {
      url = "github:cachix/pre-commit-hooks.nix/98ad280009bf252197b1ea9f47830b1792c48659";
      inputs.nixpkgs.follows = "nixpkgs";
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
