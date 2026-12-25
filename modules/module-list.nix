{ inputs }:
{
  # Upstream owns the option definitions and the session integration.
  denial = inputs.denial.nixosModules.denial;
  flclash = ./flclash.nix;
  sing-box-app = ./sing-box-app.nix;
  steam-aarch64 = {
    imports = [
      (inputs.steam-aarch64-source + "/module.nix")
      ./steam-aarch64.nix
    ];
  };
}
