{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  version = "0.1.0";
  release = "67";
  baseRelease = "49";
  gappsVersion = "4.9.20260513";
  gappsRelease = "49";
  assets = {
    x86_64-linux = {
      arch = "x86_64";
      runtime = "6f5beb352218845b07c6febf22c43c83b4f9d80df9610e300f1c34fe72a93f72";
      image = "f48b57cf11e9cea4f52e07cd0b3bc971de42b184c7e60600c6892342c7f1f3bc";
      base = "aa313d072f8935c6c56732a7440a2d7bab8eb797540e30e07411ca91b95f726e";
      gapps = "30b55b14072543d28e40e8468b92e73ba8265674924ea7954b5b3c24be7b4b85";
    };
  };
in
lib.optionalAttrs (builtins.hasAttr system assets) (
  let
    asset = assets.${system};
    fetchAsset =
      name: assetVersion: assetRelease:
      pkgs.fetchurl {
        url = "https://github.com/denialwm/droidloom/releases/download/packages/droidloom-${name}-${assetVersion}-${assetRelease}-${asset.arch}.pkg.tar.zst";
        sha256 = asset.${name};
      };
    runtime = fetchAsset "runtime" version release;
    image = fetchAsset "image" version release;
    gapps = fetchAsset "gapps" gappsVersion gappsRelease;
    # Changes far less often than the rest, so each version is stored once.
    base = pkgs.stdenv.mkDerivation {
      pname = "droidloom-base";
      version = "${version}-${baseRelease}";
      src = fetchAsset "base" version baseRelease;
      nativeBuildInputs = [ pkgs.libarchive ];
      dontUnpack = true;
      dontFixup = true;
      installPhase = ''
        mkdir $out
        bsdtar -xf $src -C $out --strip-components=1 usr
      '';
    };
    hostTools = with pkgs; [
      android-tools
      coreutils
      e2fsprogs
      glibc.bin
      iproute2
      iptables
      nftables
      rsync
      shadow
      systemd
      gnutar
      util-linux
      zstd
    ];
    mkDroidloom =
      {
        withGapps ? false,
      }:
      pkgs.stdenv.mkDerivation {
        pname = if withGapps then "droidloom-gapps" else "droidloom";
        version = "${version}-${release}";
        srcs = [
          runtime
          image
        ]
        ++ lib.optional withGapps gapps;
        nativeBuildInputs = [
          pkgs.autoPatchelfHook
          pkgs.libarchive
          pkgs.makeWrapper
        ];
        buildInputs = [
          pkgs.libdrm
          pkgs.libgbm
          pkgs.libgcc
          pkgs.libxkbcommon
          pkgs.pipewire
          pkgs.wayland
        ];
        # Opened while running.
        runtimeDependencies = [ pkgs.vulkan-loader ];
        dontUnpack = true;
        # Android's programs are prebuilt and must not be patched or stripped.
        dontStrip = true;
        dontPatchELF = true;
        dontPatchShebangs = true;
        dontAutoPatchelf = true;
        installPhase = ''
          runHook preInstall
          mkdir $out
          for archive in $srcs; do
            bsdtar -xf $archive -C $out --strip-components=1 usr
          done
          rm -rf $out/share/libalpm
          ln -s ${base}/lib/droidloom/images/images/*.img $out/lib/droidloom/images/images/
          # Unit Exec lines hard-code /usr/bin paths: systemctl and env live
          # outside the package, everything else is one of our own binaries.
          sed -i "s|/usr/bin/systemctl|${pkgs.systemd}/bin/systemctl|g; s|/usr/bin/env|${pkgs.coreutils}/bin/env|g; s|/usr/bin/|$out/bin/|g" \
            $out/lib/systemd/*/*.service
          runHook postInstall
        '';
        postFixup = ''
          autoPatchelf $out/bin $out/lib/droidloom/droidloom-package-helper
          for program in $out/bin/* $out/lib/droidloom/droidloom-package-helper; do
            wrapProgram "$program" --prefix PATH : ${lib.makeBinPath hostTools}
          done
        '';
        meta = {
          description = "Run Android apps in native Wayland windows";
          homepage = "https://github.com/denialwm/droidloom";
          license = [
            lib.licenses.gpl3Plus
            lib.licenses.asl20
            lib.licenses.mit
          ];
          sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
          mainProgram = "droidloomctl";
          maintainers = [ ];
        };
      };
  in
  {
    packages.droidloom = mkDroidloom { };
    packages.droidloom-gapps = mkDroidloom { withGapps = true; };
  }
)
