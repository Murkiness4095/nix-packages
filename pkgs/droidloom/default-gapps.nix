{
  lib,
  stdenv,
  fetchurl,
  runCommand,
  writeShellScript,
  libarchive,
  brotli,
  qemu-user,
  mkDroidloomGapps,
  x86Aapt,
}:
droidloom:
let
  system = stdenv.hostPlatform.system;
  archiveSha256 = "d8783d8ff9b47bc70047624e81901652acf2506811df4324c66c11b7b0395fb7";
  archive = fetchurl {
    url = "https://downloads.sourceforge.net/project/litegapps/litegapps/arm64/37/lite/2026-05-13/LiteGapps-arm64-17.0-20260513-official.zip";
    sha256 = archiveSha256;
  };

  x86Archive = fetchurl {
    url = "https://github.com/litegapps/litegapps/releases/download/lite-build-20260709-3/LiteGapps-x86_64-15.0-20260709-official.zip";
    sha256 = "74d8284188ba155fcfb76f2c1b25f93e77b415d2b8deafba5115fb6ac5b5366a";
  };
  x86PlayApks =
    runCommand "droidloom-x86-play-apks"
      {
        nativeBuildInputs = [
          libarchive
          brotli
        ];
      }
      ''
        set -o pipefail
        bsdtar -xOf ${x86Archive} files/files.tar.br | brotli -d -c > payload.tar
        mkdir "$out"
        for name in GmsCore Phonesky; do
          bsdtar -xOf payload.tar "x86_64/35/system/product/priv-app/$name/$name.apk" > "$out/$name.apk"
          test -s "$out/$name.apk"
        done
      '';
in
mkDroidloomGapps (
  {
    inherit
      system
      droidloom
      archive
      archiveSha256
      ;
  }
  // lib.optionalAttrs stdenv.hostPlatform.isx86_64 {
    playServicesApk = "${x86PlayApks}/GmsCore.apk";
    playStoreApk = "${x86PlayApks}/Phonesky.apk";
  }
  // lib.optionalAttrs stdenv.hostPlatform.isAarch64 {
    # The SDK ships Linux aapt2 only for x86-64. Emulate just this tool;
    # the image builder and the resulting Android image both stay ARM64.
    aapt2 = writeShellScript "droidloom-aapt2" ''
      exec ${qemu-user}/bin/qemu-x86_64 ${lib.getExe x86Aapt} "$@"
    '';
  }
)
