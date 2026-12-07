{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      pname = "librewolf";
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;

      # 发布页（人类可读）：https://codeberg.org/librewolf/bsys6/releases
      # 官方 CDN 的版本目录和文件名均由 version 派生，升级只改 sources.json。
      srcUrl = file: "https://dl.librewolf.net/librewolf/${version}/${file}";

      # 上游各平台产物：Linux 为 AppImage，macOS 为内含 LibreWolf.app 的 .dmg（上游无 macOS AppImage）。
      artifacts = {
        x86_64-linux = "${pname}-${version}-linux-x86_64-appimage.AppImage";
        aarch64-linux = "${pname}-${version}-linux-arm64-appimage.AppImage";
        aarch64-darwin = "${pname}-${version}-macos-arm64-package.dmg";
      };

      src = pkgs.fetchurl {
        url = srcUrl artifacts.${system};
        hash = hashes.${system};
      };

      # AppImage 里的应用内容（usr/bin 目录树 + net.librewolf.LibreWolf.desktop + librewolf.png）
      appimageContents = pkgs.appimageTools.extract {
        inherit pname version src;
      };

      # LibreWolf 默认 privacy.sanitize.sanitizeOnShutdown = true，且未显式关闭
      # cookies/storage，导致关闭/重启后所有站点登录丢失（只有 Firefox Account 保留）。
      # 用系统策略关掉 sanitiser，避免依赖 profile 里的 user.js。
      patchedContents =
        pkgs.runCommand "librewolf-${version}-contents" { nativeBuildInputs = [ pkgs.jq ]; }
          ''
            cp -r ${appimageContents} $out
            chmod -R u+w $out
            jq '.policies.SanitizeOnShutdown = {
              Cookies: false,
              Cache: false,
              SiteSettings: false,
              OfflineApps: false,
              Sessions: false,
              History: false,
              FormData: false,
              Downloads: false
            }' "$out/usr/bin/distribution/policies.json" > "$out/usr/bin/distribution/policies.json.new"
            mv "$out/usr/bin/distribution/policies.json.new" "$out/usr/bin/distribution/policies.json"
          '';

      meta = {
        description = "A custom version of Firefox, focused on privacy, security and freedom";
        homepage = "https://librewolf.net";
        license = lib.licenses.mpl20;
        platforms = builtins.attrNames artifacts;
        mainProgram = pname;
        sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
      };
    in
    lib.mkIf (builtins.hasAttr system artifacts) {
      packages.librewolf =
        if pkgs.stdenv.hostPlatform.isDarwin then
          # macOS 没有 AppImage，用上游 .dmg 里的 LibreWolf.app：
          # 保持上游代码签名（dontFixup），只补一个 CLI 入口
          pkgs.stdenv.mkDerivation {
            inherit
              pname
              version
              src
              meta
              ;

            # .dmg 解包后顶层就是 LibreWolf.app，没有单一顶层目录
            sourceRoot = ".";

            nativeBuildInputs = [
              pkgs.undmg
              pkgs.makeWrapper
            ];

            # fixup 会破坏 .app 的代码签名
            dontFixup = true;

            installPhase = ''
              runHook preInstall

              mkdir -p $out/Applications
              mv LibreWolf.app $out/Applications/

              makeWrapper $out/Applications/LibreWolf.app/Contents/MacOS/${pname} $out/bin/${pname}

              runHook postInstall
            '';
          }
        else
          pkgs.appimageTools.wrapAppImage {
            inherit
              pname
              version
              meta
              ;

            contents = patchedContents;

            extraPkgs =
              pkgs: with pkgs; [
                libnotify
                # Bilibili 等站点的 HTML5 播放器依赖系统的 ffmpeg 解码器（H.264/AAC 等），
                # AppImage 自带的 LibreWolf 会通过 dlopen 加载 libavcodec 等库。
                ffmpeg
                libva
              ];

            extraInstallCommands = ''
              install -m 444 -D ${appimageContents}/net.librewolf.LibreWolf.desktop \
                $out/share/applications/net.librewolf.LibreWolf.desktop
              install -m 444 -D ${appimageContents}/librewolf.png \
                $out/share/icons/hicolor/512x512/apps/librewolf.png
            '';
          };
    };
}
