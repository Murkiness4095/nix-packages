{ lib, pkgs, ... }:
{
  programs.steam-aarch64.package = lib.mkDefault pkgs.steam-aarch64;
}
