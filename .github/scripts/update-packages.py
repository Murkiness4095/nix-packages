"""Refresh one package source (or one shared package input) for a review branch."""

import json
import subprocess
import sys
from pathlib import Path

from package_catalog import PACKAGES
from update_lib import *
from updaters import *


def targets():
    pkgs = [
        name
        for name, entry in PACKAGES.items()
        if entry["updates"] is not None and not Path("pkgs", name, ".no-autoupdate").exists()
    ]
    configured = BINARY_RELEASES.keys() | PACKAGE_SOURCE_UPDATES.keys() | {
        "dengshell",
        "denial",
        "dimcode",
        "doona-web",
        "flclash",
        "helium",
        "honk-core",
        "librewolf",
        "libreoffice",
        "onekey-wallet",
        "steam-aarch64",
        "thorium",
    }
    if missing := sorted(name for name in pkgs if name not in configured):
        raise ValueError(f"Missing updater or .no-autoupdate: {', '.join(missing)}")
    return [*pkgs, "nixpkgs", "nixpak"]


def main(package, probe=False):
    if package == "steam-aarch64":
        url = "https://github.com/kossLAN/steam-aarch64-nix"
        rev = run("git", "ls-remote", url, "HEAD").split()[0]
        if probe and f"/{rev}\"" in Path("flake.nix").read_text():
            return
        require_update(probe)
        pin_input("steam-aarch64-source", f"github:kossLAN/steam-aarch64-nix/{rev}")
    elif package == "denial":
        url = "https://github.com/denialwm/denial"
        rev = run("git", "ls-remote", url, "refs/heads/main").split()[0]
        if probe and f"github:denialwm/denial/{rev}" in Path("flake.nix").read_text():
            return
        require_update(probe)
        pin_input("denial", f"github:denialwm/denial/{rev}")
    elif package in ("nixpkgs", "nixpak"):
        if package == "nixpak":
            rev = run("git", "ls-remote", "https://github.com/nixpak/nixpak", "HEAD").split()[0]
            if probe and f"/{rev}\"" in Path("flake.nix").read_text():
                return
            require_update(probe)
            pin_input("nixpak", f"github:nixpak/nixpak/{rev}")
        else:
            require_update(probe)
            subprocess.run(["nix", "flake", "update", "nixpkgs"], check=True)
    elif package == "dengshell":
        update_dengshell(Path("pkgs/dengshell/sources.json"), probe)
    elif package == "dimcode":
        update_dimcode(Path("pkgs/dimcode/sources.json"), probe)
    elif package == "helium":
        update_helium(Path("pkgs/helium/sources.json"), probe)
    elif package == "thorium":
        update_thorium(Path("pkgs/thorium/sources.json"), probe)
    elif package == "librewolf":
        update_librewolf(Path("pkgs/librewolf/sources.json"), probe)
    elif package == "libreoffice":
        update_libreoffice(Path("pkgs/libreoffice/sources.json"), probe)
    elif package in BINARY_RELEASES:
        update_binary(package, Path("pkgs") / package / "sources.json", probe)
    else:
        pkg_dir = Path("pkgs") / package
        if package == "flclash":
            path = pkg_dir / "package.nix"
            flclash(path, path.read_text(), probe)
            return
        if package == "doona-web":
            path = pkg_dir / "package.nix"
            doona(path, path.read_text(), probe)
            return
        if package == "honk-core":
            path = pkg_dir / "package.nix"
            honk(path, path.read_text(), probe)
            return
        path = pkg_dir / "default.nix"
        text = path.read_text()
        if package == "onekey-wallet":
            onekey(path, text, probe)
            return
        if package not in PACKAGE_SOURCE_UPDATES:
            raise ValueError(f"No updater configured for {package}; add .no-autoupdate or an updater")
        updated = PACKAGE_SOURCE_UPDATES[package](text, probe)
        if updated != text:
            path.write_text(updated)


def probe_package(package):
    try:
        main(package, probe=True)
    except UpdateAvailable:
        return True, "Scheduled for update"
    except UpdateDeferred as deferred:
        return False, str(deferred)
    except Exception as error:
        print(f"{package}: probe failed; retry in update job: {error}", file=sys.stderr)
        return True, "Probe failed; retrying in update job"
    return False, "No candidate changes"


if __name__ == "__main__":
    if sys.argv[1] == "--targets":
        print(json.dumps(targets()))
    elif sys.argv[1] == "--plan":
        from concurrent.futures import ThreadPoolExecutor

        packages = list(dict.fromkeys(json.loads(sys.argv[2])))
        if unknown := sorted(set(packages) - set(targets())):
            raise SystemExit(f"Unknown update targets: {', '.join(unknown)}")
        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(probe_package, packages))
        if len(sys.argv) > 3:
            with Path(sys.argv[3]).open("a") as summary:
                print("### Update probe\n\n| Package | Result |\n| --- | --- |", file=summary)
                for name, (_, result) in zip(packages, results):
                    safe = " ".join(result.split()).replace("|", "&#124;")
                    print(f"| {name} | {safe} |", file=summary)
        print(json.dumps([name for name, (selected, _) in zip(packages, results) if selected]))
    else:
        main(sys.argv[1])
