{
  brave-origin = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = {
      github = "brave/brave-browser";
      assets = {
        amd64 = "brave-origin_{version}_amd64.deb";
        arm64 = "brave-origin_{version}_arm64.deb";
        dmg = "Brave-Origin-arm64.dmg";
      };
    };
    checkLauncher = true;
  };

  dengshell = {
    platforms = [ "x86_64-linux" ];
    updates = "custom";
    checkLauncher = true;
    linuxDesktop = "dengshell";
  };

  denial = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = "custom";
  };

  dingtalk-unwrapped = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = "custom";
    relatedBuilds = [ "dingtalk" ];
    publicBuild = false;
    checkLauncher = true;
  };

  doona-web = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = null;
    mainProgram = false;
  };

  droidloom = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = "custom";
    dataOutputs = [ "droidloom-gapps" ];
  };

  flclash = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = "custom";
  };

  honk-core = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = null;
  };

  hyprism = {
    platforms = [
      "x86_64-linux"
      "aarch64-darwin"
    ];
    updates = {
      github = "hyprismteam/HyPrism";
      assets = {
        appimage = "Hyprism-linux-x64-{version}.AppImage";
        dmg = "Hyprism-mac-arm64-{version}.dmg";
      };
    };
    checkLauncher = true;
    linuxDesktop = "io.github.hyprismteam.Hyprism";
  };

  kephal = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = null;
    checkLauncher = true;
    linuxDesktop = "kephal";
  };

  kephal-zui = {
    platforms = [ "x86_64-linux" ];
    updates = null;
    checkLauncher = true;
    linuxDesktop = "kephal-zui";
  };

  librewolf = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = "custom";
    checkLauncher = true;
    linuxDesktop = "net.librewolf.LibreWolf";
  };

  meatshell = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = {
      github = "yituorou/meatshell";
      assets = {
        x86_64-linux = "meatshell-v{version}-linux-x86_64.tar.gz";
        aarch64-linux = "meatshell-v{version}-linux-aarch64.tar.gz";
      };
    };
    checkLauncher = true;
    linuxDesktop = "meatshell";
  };

  omp-gui = {
    platforms = [
      "x86_64-linux"
      "aarch64-darwin"
    ];
    updates = {
      github = "nornzach/oh-my-pi-gui";
      assets = {
        appimage = "omp-{version}.AppImage";
        dmg = "omp-{version}-arm64.dmg";
      };
    };
    checkLauncher = true;
    linuxDesktop = "omp-gui";
  };

  omp-studio = {
    platforms = [
      "x86_64-linux"
      "aarch64-darwin"
    ];
    updates = {
      github = "the-snowpear/omp-studio";
      assets = {
        appimage = "OMP-Studio-{version}-linux-x64.AppImage";
        dmg = "OMP-Studio-{version}-macos-arm64.dmg";
      };
    };
    checkLauncher = true;
    linuxDesktop = "omp-studio";
  };

  onekey-wallet = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = "custom";
    checkLauncher = true;
    linuxDesktop = "onekey-wallet";
  };

  shotori = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = {
      github = "shotori-screenshot/shotori";
      assets = {
        x86_64-linux = "shotori-v{version}-x86_64.tar.gz";
        aarch64-linux = "shotori-v{version}-aarch64.tar.gz";
      };
    };
    checkLauncher = true;
    linuxDesktop = "shotori";
  };

  sing-box-app = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = {
      github = "SagerNet/sing-box";
      assets = {
        aarch64-darwin = "SFM-{version}-Universal.pkg";
      };
    };
    checkLauncher = true;
    linuxDesktop = "sing-box";
  };

  steam-aarch64 = {
    platforms = [ "aarch64-linux" ];
    updates = "custom";
    publicBuild = false;
  };

  tine = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = {
      github = "martinkoutecky/tine";
      assets = {
        x86_64-linux = "Tine_{version}_amd64.AppImage";
        aarch64-linux = "Tine_{version}_aarch64.AppImage";
        aarch64-darwin = "Tine_{version}_universal.dmg";
      };
    };
    checkLauncher = true;
    linuxDesktop = "Tine";
  };
}
