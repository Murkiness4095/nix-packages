{
  lib,
  aapt,
  apksigner,
  runCommand,
  attr,
  e2fsprogs,
  erofs-utils,
  fakeroot,
  jre_headless,
  libarchive,
  xz,
}@pkgs:
{
  droidloom,
  builderDroidloom ? droidloom,
  archive,
  archiveSha256,
  aapt2 ? lib.getExe pkgs.aapt,
  apksigner ? lib.getExe pkgs.apksigner,
  playServicesApk ? null,
  playStoreApk ? null,
}:
assert lib.assertMsg (
  (playServicesApk == null) == (playStoreApk == null)
) "Supply both native Play APKs or omit both.";
let
  args = [
    "--archive"
    archive
    "--sha256"
    archiveSha256
    "--base"
    "${droidloom}/lib/droidloom/images"
    "--aapt2"
    aapt2
    "--apksigner"
    apksigner
  ]
  ++ lib.optionals (playServicesApk != null) [
    "--play-services-apk"
    playServicesApk
    "--play-store-apk"
    playStoreApk
  ];
in
runCommand "droidloom-gapps-${droidloom.version}"
  {
    meta.sourceProvenance =
      with lib.sourceTypes;
      [ fromSource ] ++ lib.optional (playServicesApk != null) binaryNativeCode;
    nativeBuildInputs = [
      attr
      e2fsprogs
      erofs-utils
      fakeroot
      jre_headless
      libarchive
      xz
    ];
  }
  ''
    ${lib.getExe' builderDroidloom "droidloom-gapps"} build ${lib.escapeShellArgs args} --output "$TMPDIR/gapps"
    mv "$TMPDIR/gapps" "$out"
    test -s "$out/manifest.json"
    test -s "$out/images/product.img"
    test -s "$out/images/system_ext.img"
  ''
