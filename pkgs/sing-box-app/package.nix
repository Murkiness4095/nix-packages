{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  fetchPnpmDeps,
  fetchurl,
  makeDesktopItem,
  rustPlatform,
  sing-box,
  sing-box-dashboard,
  stdenvNoCC,
  buf,
  copyDesktopItems,
  cpio,
  makeBinaryWrapper,
  pbzx,
  pnpm_11,
  pnpmConfigHook,
  xar,
  electron_43,
}:
let
  pname = "sing-box-app";
  meta = {
    description = "Desktop client for sing-box";
    homepage = "https://github.com/SagerNet/sing-box-for-desktop";
    license = lib.licenses.gpl3Plus;
    mainProgram = pname;
    sourceProvenance = with lib.sourceTypes; [ fromSource ];
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    maintainers = [ ];
  };
in
if stdenvNoCC.hostPlatform.isDarwin then
  import ./darwin.nix {
    inherit
      pname
      meta
      lib
      fetchurl
      stdenvNoCC
      cpio
      makeBinaryWrapper
      pbzx
      xar
      ;
  }
else
  import ./linux.nix {
    inherit
      pname
      meta
      lib
      buildNpmPackage
      fetchFromGitHub
      fetchPnpmDeps
      makeDesktopItem
      rustPlatform
      sing-box
      sing-box-dashboard
      stdenvNoCC
      buf
      copyDesktopItems
      makeBinaryWrapper
      pnpm_11
      pnpmConfigHook
      electron_43
      ;
  }
