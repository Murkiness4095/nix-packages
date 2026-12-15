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

  dimcode = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = "custom";
    checkLauncher = true;
  };

  doona-web = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = "custom";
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
    updates = "custom";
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

  kephal-zui = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = null;
    checkLauncher = true;
    linuxDesktop = "kephal-zui";
  };

  libreoffice = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = "custom";
    checkLauncher = true;
    linuxDesktop = "libreoffice-startcenter";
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

  miyu = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    updates = {
      github = "miyu-agent/miyu";
      assets = {
        x86_64-linux = "miyu-agent-desktop-{version}-linux-x86_64.deb";
        aarch64-linux = "miyu-agent-desktop-{version}-linux-aarch64.deb";
      };
    };
    checkLauncher = true;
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

  sereingram = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = null;
    checkLauncher = true;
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

  uotan-toolbox = {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    updates = {
      github = "Uotan-Dev/UotanToolboxNT";
      assets = {
        x86_64-linux = "UotanToolbox_Linux_x64_{version}.AppImage";
        aarch64-linux = "UotanToolbox_Linux_arm64_{version}.AppImage";
        aarch64-darwin = "UotanToolbox_macOS_arm64_{version}.zip";
      };
    };
    checkLauncher = true;
  };
}
