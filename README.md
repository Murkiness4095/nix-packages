# nix-packages

Import the same flake revision on both NixOS hosts:

```nix
inputs.nix-packages.url = "github:Murkiness4095/nix-packages";
```

Add the public Cachix cache to each host's NixOS configuration:

```nix
nix.settings = {
  extra-substituters = [ "https://nix-packages.cachix.org" ];
  extra-trusted-public-keys = [
    "nix-packages.cachix.org-1:Mx8MBa+WI8CVVfbGr2MArBvR6ZYkiuoRjmuwMR5nkAk="
  ];
};
```

Use `inputs.nix-packages.packages.${pkgs.stdenv.hostPlatform.system}.<package>`
to select the exact derivation built by CI. Keep the package flake's nixpkgs
lock in use. Overriding its nixpkgs input can change the store paths and cause
local builds. Activate the cache settings before relying on it for a rebuild.

GitHub Actions builds packages on native x86-64 Linux, ARM64 Linux and ARM64
macOS runners. Successful builds from main are uploaded even if another package
on the same runner fails. Pull requests can read the cache.

Create a write token for the cache in Cachix and store it as the
`CACHIX_AUTH_TOKEN` repository Actions secret. For example, run
`gh secret set CACHIX_AUTH_TOKEN` and paste the token at the prompt. Hosts
downloading from the public cache only need the URL and public key above.

## Repository layout

- `flake/` defines supported systems, formatting and shared flake outputs.
- `pkgs/` holds package definitions. A single-file package uses `<name>.nix`; a
  package with patches, scripts or data files uses `<name>/default.nix`. NixPak
  wrappers and their shared sandbox policy live in `pkgs/nixpak/`.
- `modules/` exports the NixOS modules that configure and enable packages.


## Tern

Tern's upstream artifact requires an authenticated Stencil session. The public
workflow excludes it. For a local build, download the exact artifact listed in
`pkgs/tern.nix` through your authenticated session and seed the fixed-output
store path with `nix store add --mode flat ./<artifact-name>` before building.

## Denial

Import the same module on x86-64 and ARM64 NixOS:

```nix
{
  imports = [ inputs.nix-packages.nixosModules.denial ];
  programs.denial.enable = true;
}
```

CI builds the Rust compositor and its native helpers from the pinned source.
The package uses the matching upstream Flutter shell, engine, and Settings
bundles. Device-specific kernel, graphics and input settings belong in the
host configuration.

## Droidloom

The independent NixOS module supports x86-64 and ARM64. It can be imported
alongside the Denial module or used with another compatible Wayland compositor.

```nix
{
  imports = [ inputs.nix-packages.nixosModules.droidloom ];
  virtualisation.droidloom = {
    enable = true;
    user = "your-desktop-user";
  };
}
```

CI builds the host Rust programs using a pinned source revision and packages
them with the matching, hash-pinned upstream Android release. The host kernel
must provide Binder and binderfs. After activating the module, run
`droidloomctl start` as the configured desktop user in the Wayland session and
approve the first-time administration prompt. Use `droidloom-doctor` to check
the host before launching Android apps.

### Optional GApps

In your own NixOS configuration, call the GApps builder with a privately
supplied Android 17 LiteGapps regular lite ZIP, its hexadecimal SHA-256,
and the Android SDK Build Tools executables.

```nix
{ pkgs, ... }:
let
  gapps = inputs.nix-packages.lib.mkDroidloomGapps {
    system = pkgs.stdenv.hostPlatform.system;
    archive = ./LiteGapps-arm64-17.0.zip;
    archiveSha256 = "<64-hex-digit SHA-256>";
    aapt2 = "${androidBuildTools}/bin/aapt2";
    apksigner = "${androidBuildTools}/bin/apksigner";
  };
in {
  virtualisation.droidloom.gappsDirectory = "${gapps}";
}
```

Here `inputs` is your host flake's inputs and `androidBuildTools` is your
Android SDK Build Tools package. Keep the ZIP out of public repositories.
On x86-64, when using an ARM64 archive, also supply `playServicesApk` and
`playStoreApk` with native x86-64 APKs that satisfy the upstream signing
requirements. See the [upstream build guide](https://github.com/denialwm/droidloom/blob/4df8af92c2add42f14ed6a2c8e1291ce90bf0255/docs/BUILDING.md#optional-google-apps).

The builder uses the base images of the flake's Droidloom package for the
selected system. If you override the module's package, pass the same package
as `droidloom` to the builder. You can also set `gappsDirectory` to an
existing root-owned add-on directory. Set the option before the first
`droidloomctl start` with fresh Android data. Removing the option preserves
the existing cell's GApps selection and data. Public CI builds the runtime
and builder. Build and cache your GApps derivation privately.

## NixPak desktop apps

The app definitions from [nixpak-apps](https://github.com/Murkiness4095/nixpak-apps)
are also available here under `packages.<system>`. The original repository
remains available with its own Git history. Replace the input reference in
your host configuration to use the migrated packages:

```nix
inputs.nix-packages.packages.${pkgs.stdenv.hostPlatform.system}.wechat
```

App IDs and data under `~/.var/app/` carry over. The sandbox wrappers are
Linux-only and exported on the architectures their underlying apps support.
Use `lib.nixpak.common` and `lib.nixpak.fonts` to reuse the shared definitions.
See [sandbox policy](docs/nixpak-sandbox-policy.md) for the per-app settings.
The public-cache workflow excludes the imported proprietary apps. Their package
outputs remain available for your own builds.
