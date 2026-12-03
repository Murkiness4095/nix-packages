{
  imports = [
    ./bottles
    ./dingtalk
    ./feishu
    ./heroic
    ./nheko
    ./qq
    ./telegram
    ./vesktop
    ./wechat-uos
    ./wechat
  ];

  flake.lib.nixpak = {
    common = ./common.nix;
    fonts = ./lib/fonts.nix;
  };
}
