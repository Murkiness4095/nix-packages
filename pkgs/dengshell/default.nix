{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) tag hash;
      archiveHash = builtins.convertHash {
        inherit hash;
        hashAlgo = "sha256";
        toHashFormat = "base16";
      };
      homepage = "https://github.com/BitsFlowCloud/DengShell";
      supported = system == "x86_64-linux";

      # deb Depends: libc6 >= 2.35, libgtk-3-0 | libgtk-3-0t64, libwebkit2gtk-4.1-0,
      #             iputils-ping, bash
      # ELF NEEDED: libX11 / libgtk-3 / libgdk-3 / libgdk_pixbuf-2.0 / libgio-2.0 /
      #             libgobject-2.0 / libglib-2.0 / libwebkit2gtk-4.1 / libsoup-3.0 /
      #             libjavascriptcoregtk-4.1 / libc
      runtimeLibs = with pkgs; [
        gdk-pixbuf
        glib
        gtk3
        libx11
        libsoup_3
        webkitgtk_4_1
      ];

      # start.sh 的启动前检查会用到 ldd（glibc）与 ping（iputils），并用 bash 的进程替换
      runtimeBins = with pkgs; [
        bash
        glibc
        iputils
      ];

      pkg = pkgs.stdenv.mkDerivation {
        pname = "dengshell";
        version = lib.removePrefix "v" tag;
        src = pkgs.fetchurl {
          urls = [
            "https://github.com/Murkiness4095/nix-packages/releases/download/dengshell-source-${archiveHash}/DengShell-linux-x64.deb"
            "${homepage}/releases/download/${tag}/DengShell-linux-x64.deb"
          ];
          inherit hash;
        };

        # 用 dpkg 直接解 deb，不走 unpackPhase
        nativeBuildInputs = [
          pkgs.dpkg
          pkgs.makeWrapper
        ];
        dontUnpack = true;

        # patchelf 会破坏这个 Go 二进制的入口（启动即 SIGSEGV），
        # 因此保留上游 ELF，仅用 wrapper 提供库路径。
        dontPatchELF = true;
        dontStrip = true;
        buildInputs = runtimeLibs;

        installPhase = ''
          runHook preInstall

          dpkg-deb --extract "$src" .
          chmod -R u+w .

          # start.sh 会 cd 到自身 ../.. 并以相对路径找 ./dengshell，
          # 所以整个 opt/dengshell 树（含 support/docs/licenses）原样保留。
          mkdir -p "$out/libexec/dengshell"
          cp -r opt/dengshell/. "$out/libexec/dengshell/"
          chmod 0755 \
            "$out/libexec/dengshell/dengshell" \
            "$out/libexec/dengshell/data/support/start.sh"

          install -Dm644 usr/share/icons/hicolor/256x256/apps/dengshell.png \
            "$out/share/icons/hicolor/256x256/apps/dengshell.png"
          install -Dm644 usr/share/doc/dengshell/copyright \
            "$out/share/doc/dengshell/copyright"

          install -Dm644 usr/share/applications/dengshell.desktop \
            "$out/share/applications/dengshell.desktop"
          # 官方 desktop 项 Exec 写死 /opt/dengshell，Nix 下改写为带环境的 wrapper
          substituteInPlace "$out/share/applications/dengshell.desktop" \
            --replace-fail /opt/dengshell/data/support/start.sh "$out/bin/dengshell"

          makeWrapper "$out/libexec/dengshell/data/support/start.sh" "$out/bin/dengshell" \
            --prefix PATH : ${lib.makeBinPath runtimeBins} \
            --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibs} \
            --set-default WEBKIT_DISABLE_DMABUF_RENDERER 1 \
            --suffix XDG_DATA_DIRS : "$out/share:${pkgs.gdk-pixbuf}/share"

          runHook postInstall
        '';

        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          LC_ALL=C LD_LIBRARY_PATH=${lib.makeLibraryPath runtimeLibs} \
            ${lib.getBin pkgs.glibc}/bin/ldd "$out/libexec/dengshell/dengshell" > dependencies
          if grep 'not found' dependencies; then
            exit 1
          fi
          runHook postInstallCheck
        '';

        meta = {
          description = "Native SSH terminal and server workbench (GTK3 / WebKitGTK 4.1)";
          inherit homepage;
          license = lib.licenses.mit;
          mainProgram = "dengshell";
          platforms = [ "x86_64-linux" ];
          sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
        };
      };
    in
    lib.mkIf supported {
      packages.dengshell = pkg;
    };
}
