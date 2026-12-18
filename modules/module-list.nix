{ inputs }:
{
  dae = ./dae.nix;
  # Upstream owns the option definitions and the session integration.
  denial = inputs.denial.nixosModules.denial;
  # Source-built package plus upstream's operational wiring, with the
  # nix-packages GApps add-on.
  droidloom = ./droidloom.nix;
  flclash = ./flclash.nix;
  honk-core = ./honk-core.nix;
  sing-box-app = ./sing-box-app.nix;
  steam-aarch64 = {
    imports = [
      (inputs.steam-aarch64-source + "/module.nix")
      ./steam-aarch64.nix
    ];
  };
}
