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
    inputs.nix-packages.packages.${pkgs.stdenv.hostPlatform.system}.flclash
  ];
}
```

List packages and NixOS modules with `nix flake show github:Murkiness4095/nix-packages`.
Import modules from `inputs.nix-packages.nixosModules`.

Module defaults point at this flake's packages through the overlay, so apply it
in the same configuration (an explicit `package` option does not need it). The
overlay re-exports the flake's own package set, so it matches the derivations
published to the binary cache without rebuilding against your nixpkgs:

```nix
{
  nixpkgs.overlays = [ inputs.nix-packages.overlays.default ];
  imports = [ inputs.nix-packages.nixosModules.honk-core ];
}
```

The package set is also available as `inputs.nix-packages.overlays.default`,
`inputs.nix-packages.lib` and `inputs.nix-packages.packageMetadata`.

Platform support is declared per package: `honk-core`, `doona-web` and the
`dae` / `honk-core` NixOS modules are Linux-only, and `denial` plus its
`programs.denial` NixOS module are currently x86_64-linux only. `sing-box-app`
ships the Electron desktop client on Linux and the SFM app on macOS.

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

The overlay and direct `packages.${system}` references use the flake's pinned
`nixpkgs`, so they hit the binary cache. Packages passed through an explicit
`package` option are rebuilt from your own nixpkgs.

## Updating and rolling back

In your own NixOS configuration repository, update only this input and build
the target configuration before switching:

```sh
nix flake update nix-packages
sudo nixos-rebuild build --flake .#my-host
```

Review and commit the lock file change after the build succeeds. If the new
generation has already been activated and fails at runtime, use
`sudo nixos-rebuild switch --rollback` to reactivate the previous generation.
Bring the `nix-packages` input in your lock file back to the last working
revision as well, so the next rebuild uses the working packages and modules.
