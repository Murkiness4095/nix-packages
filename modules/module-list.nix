{ inputs }:
{
  dae = ./dae.nix;
  # Upstream ships the option definitions; our file only adds the
  # nix-packages defaults and integration.
  denial = {
    imports = [
      (inputs.denial-source + "/nix/module.nix")
      ./denial.nix
    ];
  };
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
