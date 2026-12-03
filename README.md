# nix-packages

## Flake

Add the input to your `flake.nix`:

```nix
inputs.nix-packages.url = "github:Murkiness4095/nix-packages";
```

In a NixOS module with access to `inputs`:

```nix
{ pkgs, inputs, ... }:
{
  environment.systemPackages = [
    inputs.nix-packages.packages.${pkgs.stdenv.hostPlatform.system}.oh-my-pi
  ];
}
```

List packages and NixOS modules with `nix flake show github:Murkiness4095/nix-packages`.
Import modules from `inputs.nix-packages.nixosModules`.

## Contributing

Package definitions live in `pkgs/`, app sandboxes in `nixpak/`, and NixOS integrations in `modules/`. See the [repository and packaging conventions](docs/CONVENTIONS.md) before adding or changing an output.

## Binary cache

Add this to your NixOS configuration and apply it before installing packages:

```nix
nix.settings = {
  extra-substituters = [ "https://nix-packages.cachix.org" ];
  extra-trusted-public-keys = [
    "nix-packages.cachix.org-1:Mx8MBa+WI8CVVfbGr2MArBvR6ZYkiuoRjmuwMR5nkAk="
  ];
};
```

Keep the package flake's pinned `nixpkgs` to match the derivations built by CI.
