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
- `pkgs/<name>/default.nix` defines a package alongside its patches and data.
  NixPak wrappers use the same layout under `pkgs/nixpak/` and share a sandbox
  policy.
- `modules/` exports the NixOS modules that configure and enable packages.


## Tern

Tern's upstream artifact requires an authenticated Stencil session. The public
workflow excludes it. For a local build, download the exact artifact listed in
`pkgs/tern/default.nix` through your authenticated session and seed the fixed-output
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

Enable GApps explicitly for a fresh Android cell:

```nix
virtualisation.droidloom = {
  enable = true;
  gapps = true;
  user = "your-desktop-user";
};
```

The module fetches pinned LiteGapps inputs and builds the add-on against the
selected Droidloom package. ARM64 runs the x86-64-only `aapt2` under user-mode
QEMU. The x86-64 variant extracts the two native Play APKs from the pinned
Android 15 archive and uses the Android 17 archive for the rest. The upstream
builder verifies APK compatibility and binds the add-on to the base images.
See the [upstream build guide](https://github.com/denialwm/droidloom/blob/4df8af92c2add42f14ed6a2c8e1291ce90bf0255/docs/BUILDING.md#optional-google-apps).

Set `gappsDirectory` only to override the generated add-on. Enable GApps before
first start with fresh Android data. Turning off the option leaves previous
cell data and its GApps selection intact. Public CI builds the runtime and
builder. The optional GApps derivation is built as part of your own system.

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

## Oh My Pi and ARM64 Steam

Use the same package input for the Oh My Pi CLI:

```nix
inputs.nix-packages.packages.${pkgs.stdenv.hostPlatform.system}.oh-my-pi
```

The CLI is available on x86-64 Linux, ARM64 Linux and Apple Silicon macOS.
Use `omp-gui` for the separate GUI package.

On ARM64 NixOS, import and enable the native Steam client:

```nix
{
  imports = [ inputs.nix-packages.nixosModules.steam-aarch64 ];
  programs.steam-aarch64.enable = true;
}
```

This uses the pinned [ARM Steam recipe](https://github.com/kossLAN/steam-aarch64-nix)
with this repository's nixpkgs and its GTK2 compatibility setting. If you
previously overrode `programs.steam-aarch64.package` to call the old flake's
recipe, remove that override to use the module's default. The ARM Steam
package is excluded from the public cache workflow.
