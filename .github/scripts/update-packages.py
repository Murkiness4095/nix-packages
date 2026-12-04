"""Refresh one package source (or one shared package input) for a review branch."""

import base64
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path


class UpdateAvailable(Exception):
    pass


def require_update(probe):
    if probe:
        raise UpdateAvailable


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def github(path):
    return json.loads(run("gh", "api", f"repos/{path}"))


def latest(repo):
    return github(f"{repo}/releases/latest")


def replace(text, pattern, value):
    text, count = re.subn(pattern, lambda match: match[1] + value + match[2], text)
    if count != 1:
        raise ValueError(f"Expected one match for {pattern}, got {count}")
    return text


def field(text, name, value):
    return replace(text, rf'(\b{re.escape(name)} = ")[^"]*(")', value)


def read_field(text, name):
    return re.search(rf'\b{re.escape(name)} = "([^"]+)"', text)[1]


def prefetched(url, unpack=False):
    command = ["nix", "store", "prefetch-file", "--json"]
    if unpack:
        command.append("--unpack")
    return json.loads(run(*command, url))


def digest(assets, name, *, hex_hash=False):
    asset = assets[name]
    published = asset.get("digest") or ""
    if published.startswith("sha256:"):
        raw = bytes.fromhex(published.removeprefix("sha256:"))
        if len(raw) != 32:
            raise ValueError(f"Invalid SHA-256 for {name}")
        return raw.hex() if hex_hash else "sha256-" + base64.b64encode(raw).decode()
    value = prefetched(asset["browser_download_url"])["hash"]
    return base64.b64decode(value.removeprefix("sha256-")).hex() if hex_hash else value


def pin_input(name, url):
    flake = Path("flake.nix")
    flake.write_text(replace(flake.read_text(), rf'({name} = \{{\s+url = ")[^"]+(")', url))
    subprocess.run(["nix", "flake", "update", name], check=True)


BINARY_RELEASES = {
    "brave-origin": ("brave/brave-browser", {
        "amd64": "brave-origin_{version}_amd64.deb",
        "arm64": "brave-origin_{version}_arm64.deb",
        "dmg": "Brave-Origin-arm64.dmg",
    }),
    "dux-edit": ("duxlabs-dev/dux-edit", {
        "amd64": "dux-edit-linux-amd64.tar.gz",
        "arm64": "dux-edit-linux-arm64.tar.gz",
    }),
    "hyprism": ("hyprismteam/HyPrism", {
        "appimage": "Hyprism-linux-x64-{version}.AppImage",
        "dmg": "Hyprism-mac-arm64-{version}.dmg",
    }),
    "oh-my-pi": ("can1357/oh-my-pi", {
        name: name for name in ("omp-linux-x64", "omp-linux-arm64", "omp-darwin-arm64")
    }),
    "omp-gui": ("nornzach/oh-my-pi-gui", {
        "appimage": "omp-{version}.AppImage", "dmg": "omp-{version}-arm64.dmg",
    }),
    "omp-studio": ("the-snowpear/omp-studio", {
        "appimage": "OMP-Studio-{version}-linux-x64.AppImage",
        "dmg": "OMP-Studio-{version}-macos-arm64.dmg",
    }),
}


def update_binary(package, path, probe=False):
    repo, filenames = BINARY_RELEASES[package]
    if package == "brave-origin":
        versions = {
            run("curl", "-fsSL", "--retry", "2", "--retry-all-errors", "--max-time", "30",
                f"https://versions.brave.com/latest/origin-release-{platform}.version")
            for platform in ("linux-x64", "linux-arm64", "macos-arm64")
        }
        # Wait for the stable release to reach all packaged platforms.
        if len(versions) != 1:
            print("Waiting for Brave Origin to reach all packaged platforms.", file=sys.stderr)
            return
        version = versions.pop()
        if not re.fullmatch(r"\d+\.\d+\.\d+", version):
            raise ValueError(f"Unexpected Brave Origin version: {version}")
        release = github(f"{repo}/releases/tags/v{version}")
    else:
        release = latest(repo)
    version = release_version(release)
    if version == json.loads(path.read_text())["version"]:
        return
    assets = {asset["name"]: asset for asset in release["assets"]}
    names = {key: name.format(version=version) for key, name in filenames.items()}
    missing = sorted(set(names.values()) - assets.keys())
    if missing:
        print(f"Waiting for {package} {version} assets: {', '.join(missing)}", file=sys.stderr)
        return
    require_update(probe)
    hashes = {key: digest(assets, name) for key, name in names.items()}
    path.write_text(json.dumps({"version": version, "hashes": hashes}, indent=2) + "\n")


def update_dengshell(path, probe=False):
    release = latest("BitsFlowCloud/DengShell")
    tag = release["tag_name"]
    if not re.fullmatch(r"v\d+(?:\.\d+)+-build\.\d+", tag):
        raise ValueError(f"Unexpected DengShell release tag: {tag}")
    assets = {asset["name"]: asset for asset in release["assets"]}
    name = "DengShell-linux-x64.deb"
    if name not in assets:
        print(f"Waiting for DengShell {tag} asset: {name}", file=sys.stderr)
        return
    # Compare the published bytes even when the tag was reused.
    if not (assets[name].get("digest") or "").startswith("sha256:"):
        raise ValueError(f"Missing published SHA-256 for DengShell {tag}")
    source = {"tag": tag, "hash": digest(assets, name)}
    if source != json.loads(path.read_text()):
        require_update(probe)
        path.write_text(json.dumps(source, indent=2) + "\n")


def release_version(release):
    tag = release["tag_name"]
    if not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        raise ValueError(f"Unexpected release tag: {tag}")
    return tag[1:]


def denial(text, probe=False):
    repo = "denialwm/denial"
    # Upstream marks its numbered releases as prereleases.
    release = max(
        (r for r in github(f"{repo}/releases?per_page=30")
         if re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", r["tag_name"])),
        key=lambda r: tuple(map(int, release_version(r).split("."))),
    )
    version = release_version(release)
    if version == read_field(text, "version"):
        return text
    require_update(probe)
    assets = {asset["name"]: asset for asset in release["assets"]}
    for arch in ("x86_64", "aarch64"):
        shell = digest(assets, f"denial-{version}-1-{arch}.pkg.tar.zst", hex_hash=True)
        engine = digest(assets, f"denial-flutter-engine-1.{version}-1-{arch}.pkg.tar.zst", hex_hash=True)
        text = replace(text, rf'(arch = "{arch}";\s+shell = ")[^"]+(")', shell)
        text = replace(text, rf'(arch = "{arch}";\s+shell = "[^"]+";\s+engine = ")[^"]+(")', engine)
    pin_input("denial-source", f"github:{repo}/{release['tag_name']}")
    return field(text, "version", version)


def droidloom(text, probe=False):
    repo = "denialwm/droidloom"
    assets = {asset["name"]: asset for asset in github(f"{repo}/releases/tags/packages")["assets"]}
    arches = ("x86_64", "aarch64")
    releases = []
    for name in assets:
        match = re.fullmatch(r"droidloom-source-(\d+\.\d+\.\d+)-(\d+)\.tar\.gz", name)
        if match:
            version, revision = match.groups()
            if all(f"droidloom-{kind}-{version}-{revision}-{arch}.pkg.tar.zst" in assets
                   for kind in ("runtime", "image") for arch in arches):
                releases.append((tuple(map(int, version.split("."))), int(revision), name))
    version_tuple, revision, source_name = max(releases)
    version = ".".join(map(str, version_tuple))
    base_revision = max(
        int(match[1])
        for name in assets
        if (match := re.fullmatch(rf"droidloom-base-{re.escape(version)}-(\d+)-x86_64\.pkg\.tar\.zst", name))
        and name.replace("x86_64", "aarch64") in assets
    )
    old = tuple(read_field(text, name) for name in ("version", "release", "baseRelease"))
    if old == (version, str(revision), str(base_revision)):
        return text
    require_update(probe)
    for arch in arches:
        block = rf'(arch = "{arch}";[^}}]*?'
        for kind, number in (("runtime", revision), ("image", revision), ("base", base_revision)):
            name = f"droidloom-{kind}-{version}-{number}-{arch}.pkg.tar.zst"
            text = replace(text, block + rf'{kind} = ")[^"]+(")', digest(assets, name, hex_hash=True))
    if old[:2] != (version, str(revision)):
        pin_input("droidloom-source", "tarball+" + assets[source_name]["browser_download_url"])
    text = replace(text, r'(  version = ")[0-9.]+(")', version)
    return field(field(text, "release", str(revision)), "baseRelease", str(base_revision))


def dingtalk(text, probe=False):
    platforms = {
        "x86_64-linux": ("win/d/qd=linux_amd64", r"com\.alibabainc\.dingtalk_([0-9.]+)_amd64\.deb"),
        "aarch64-linux": ("win/d/qd=linux_arm64", r"com\.alibabainc\.dingtalk_([0-9.]+)_arm64\.deb"),
        "aarch64-darwin": ("mac/d/qd=mac-arm64", r"DingTalk_v([0-9.]+)-Installer_(\d+)_arm64\.dmg"),
    }
    for system, (endpoint, pattern) in platforms.items():
        url = run("curl", "-fsSL", "--retry", "2", "--max-time", "60", "-r", "0-0",
                  "-o", "/dev/null", "-w", "%{url_effective}", f"https://www.dingtalk.com/{endpoint}")
        match = re.fullmatch(r"https://dtapp-pub\.dingtalk\.com/[^?#]+/" + pattern, url)
        if not match:
            raise ValueError(f"Unexpected DingTalk download URL: {url}")
        version, *build = match.groups()
        start, end = re.search(rf"{system} = rec \{{.*?\n    \}};", text, re.S).span()
        source = text[start:end]
        if read_field(source, "version") == version and (not build or read_field(source, "build") == build[0]):
            continue
        require_update(probe)
        source = field(field(source, "version", version), "hash", prefetched(url)["hash"])
        if build:
            source = field(source, "build", build[0])
        text = text[:start] + source + text[end:]
    return text


def onekey(path, text, probe=False):
    repo = "OneKeyHQ/app-monorepo"
    tag = latest(repo)["tag_name"]
    if not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        raise ValueError(f"Unexpected OneKey tag: {tag}")
    if tag[1:] == read_field(text, "version"):
        return
    require_update(probe)
    rev = github(f"{repo}/commits/{tag}")["sha"]
    src = prefetched(f"https://github.com/{repo}/archive/{rev}.tar.gz", unpack=True)
    text = field(field(text, "version", tag[1:]), "rev", rev)
    text = replace(text, r'(src = pkgs.fetchzip \{\s+url = "[^"]+";\s+hash = ")[^"]+(")', src["hash"])
    nixpkgs = run("nix", "eval", "--raw", "--impure", "--expr",
                  "(builtins.getFlake (toString ./.)).inputs.nixpkgs.outPath")
    missing = run("nix", "run", f"{nixpkgs}#yarn-berry_4.yarn-berry-fetcher", "--",
                  "missing-hashes", str(Path(src["storePath"]) / "yarn.lock"))
    path.with_name("missing-hashes.json").write_text(json.dumps(json.loads(missing), indent=2) + "\n")
    hash_pattern = r'(offlineCache = yarn-berry.passthru.fetchYarnBerryDeps \{[\s\S]*?\n        hash = ")[^"]+(")'
    path.write_text(replace(text, hash_pattern, "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="))
    with tempfile.TemporaryFile(mode="w+") as log:
        result = subprocess.run(["nix", "build", "--no-link", ".#onekey-wallet.offlineCache"],
                                stdout=log, stderr=log, text=True)
        log.seek(0)
        output = log.read()
    match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", output)
    if result.returncode == 0 or not match:
        raise RuntimeError(f"Could not determine OneKey offline cache hash:\n{output}")
    path.write_text(replace(text, hash_pattern, match[1]))


def fake_hash_build(attr):
    with tempfile.TemporaryFile(mode="w+") as log:
        result = subprocess.run(["nix", "build", "--no-link", attr], stdout=log, stderr=log, text=True)
        log.seek(0)
        output = log.read()
    match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", output)
    if result.returncode == 0 or not match:
        raise RuntimeError(f"Could not determine hash for {attr}:\n{output}")
    return match[1]


def flclash(path, text, probe=False):
    version = release_version(latest("chen08209/FlClash"))
    if version == read_field(text, "version"):
        return
    require_update(probe)
    fake = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
    text = field(text, "version", version)
    for key, attr in (("hash", ".#flclash.src"), ("vendorHash", ".#flclash"), ("cargoHash", ".#flclash")):
        text = field(text, key, fake)
        path.write_text(text)
        text = field(text, key, fake_hash_build(attr))
        path.write_text(text)


PACKAGE_SOURCE_UPDATES = {"denial": denial, "droidloom": droidloom, "dingtalk-unwrapped": dingtalk}


def targets():
    pkgs = [
        entry.name
        for entry in sorted(Path("pkgs").iterdir())
        if entry.is_dir() and not (entry / ".no-autoupdate").exists()
    ]
    return [*pkgs, "nixpkgs", "nixpak"]


def main(package, probe=False):
    if package == "steam-aarch64":
        url = "https://github.com/kossLAN/steam-aarch64-nix"
        rev = run("git", "ls-remote", url, "HEAD").split()[0]
        if probe and f"/{rev}\"" in Path("flake.nix").read_text():
            return
        require_update(probe)
        pin_input("steam-aarch64-source", f"github:kossLAN/steam-aarch64-nix/{rev}")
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
    elif package in BINARY_RELEASES:
        update_binary(package, Path("pkgs") / package / "sources.json", probe)
    else:
        pkg_dir = Path("pkgs") / package
        if package == "flclash":
            path = pkg_dir / "package.nix"
            flclash(path, path.read_text(), probe)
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


if __name__ == "__main__":
    if sys.argv[1] == "--targets":
        print(json.dumps(targets()))
    elif sys.argv[1] == "--plan":
        from concurrent.futures import ThreadPoolExecutor

        def pending(package):
            try:
                main(package, probe=True)
            except UpdateAvailable:
                return True
            except Exception as error:
                print(f"{package}: probe failed; retry in update job: {error}", file=sys.stderr)
                return True
            return False

        packages = list(dict.fromkeys(json.loads(sys.argv[2])))
        if unknown := sorted(set(packages) - set(targets())):
            raise SystemExit(f"Unknown update targets: {', '.join(unknown)}")
        with ThreadPoolExecutor(max_workers=4) as pool:
            selected = [name for name, changed in zip(packages, pool.map(pending, packages)) if changed]
        print(json.dumps(selected))
    else:
        main(sys.argv[1])
