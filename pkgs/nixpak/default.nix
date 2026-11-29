{
  imports = [
    ./bottles.nix
    ./dingtalk.nix
    ./feishu.nix
    ./heroic.nix
    ./nheko.nix
    ./qq.nix
    ./telegram.nix
    ./vesktop.nix
    ./wechat-uos.nix
    ./wechat.nix
  ];

  flake.lib.nixpak = {
    common = ./common.nix;
    fonts = ./lib/fonts.nix;
  };
}
