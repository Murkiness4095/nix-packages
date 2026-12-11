"""Refresh one package source (or one shared package input) for a review branch."""

import base64
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from package_catalog import PACKAGES


class UpdateAvailable(Exception):
    pass


class UpdateDeferred(Exception):
    pass


def wait_for_assets(probe, message):
    if probe:
        raise UpdateDeferred(message)
    print(message, file=sys.stderr)


def require_update(probe):
    if probe:
        raise UpdateAvailable


def run(*args):
    if args[0] in {"gh", "git", "curl"}:
        timeout = 120
    else:
        timeout = 900
    return subprocess.check_output(args, text=True, timeout=timeout).strip()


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
    package: (rule["github"], rule["assets"])
    for package, data in PACKAGES.items()
    if isinstance(rule := data["updates"], dict)
}


def release_on_hold(package, identity, *, probe=False):
    path = Path(".github/update-holds.json")
    holds = json.loads(path.read_text()) if path.exists() else {}
    reason = holds.get(package, {}).get(identity)
    if reason:
        wait_for_assets(probe, f"Holding {package} {identity}: {reason}")
    return bool(reason)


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
            wait_for_assets(probe, "Waiting for Brave Origin to reach all packaged platforms")
            return
        version = versions.pop()
        if not re.fullmatch(r"\d+\.\d+\.\d+", version):
            raise ValueError(f"Unexpected Brave Origin version: {version}")
        release = github(f"{repo}/releases/tags/v{version}")
    else:
        release = latest(repo)
    version = release_version(release)
    current = json.loads(path.read_text())
    if release_on_hold(package, release["tag_name"], probe=probe):
        return
    if version_key(version) < version_key(current["version"]):
        print(f"Ignoring older {package} release {version}", file=sys.stderr)
        return
    assets = {asset["name"]: asset for asset in release["assets"]}
    names = {key: name.format(version=version) for key, name in filenames.items()}
    missing = sorted(set(names.values()) - assets.keys())
    if missing:
        wait_for_assets(probe, f"Waiting for {version} assets: {', '.join(missing)}")
        return
    if version == current["version"]:
        changed = any(
            (assets[name].get("digest") or "").startswith("sha256:")
            and digest(assets, name) != current["hashes"].get(key)
            for key, name in names.items()
        )
        if not changed:
            return
    require_update(probe)
    hashes = {key: digest(assets, name) for key, name in names.items()}
    path.write_text(json.dumps({"version": version, "hashes": hashes}, indent=2) + "\n")


def librewolf_version_key(version):
    return tuple(int(part) for part in re.split(r"[.-]", version))


def update_librewolf(path, probe=False):
    releases = json.loads(
        run(
            "curl",
            "-fsSL",
            "--retry",
            "2",
            "--retry-all-errors",
            "--max-time",
            "30",
            "https://codeberg.org/api/v1/repos/librewolf/bsys6/releases?limit=50",
        )
    )
    if not isinstance(releases, list):
        raise ValueError(f"Unexpected Codeberg response: {releases}")
    candidates = [
        release
        for release in releases
        if not release["prerelease"]
        and not release["draft"]
        and re.fullmatch(r"\d+\.\d+(?:\.\d+)?-\d+", release["tag_name"])
    ]
    if not candidates:
        raise ValueError("No stable LibreWolf release found")
    version = max(candidates, key=lambda release: librewolf_version_key(release["tag_name"]))["tag_name"]
    if release_on_hold("librewolf", version, probe=probe):
        return
    current = json.loads(path.read_text())
    if librewolf_version_key(version) < librewolf_version_key(current["version"]):
        return
    sums = run(
        "curl",
        "-fsSL",
        "--retry",
        "2",
        "--retry-all-errors",
        "--max-time",
        "30",
        f"https://dl.librewolf.net/librewolf/{version}/sha256sums.txt",
    )
    published = {}
    for line in sums.splitlines():
        match = re.fullmatch(r"([0-9a-f]{64})\s+\*?(.+)", line.strip())
        if match:
            published[match[2]] = match[1]
    artifacts = {
        "x86_64-linux": f"librewolf-{version}-linux-x86_64-appimage.AppImage",
        "aarch64-linux": f"librewolf-{version}-linux-arm64-appimage.AppImage",
        "aarch64-darwin": f"librewolf-{version}-macos-arm64-package.dmg",
    }
    missing = sorted(set(artifacts.values()) - published.keys())
    if missing:
        wait_for_assets(probe, f"Waiting for {version} assets: {', '.join(missing)}")
        return
    hashes = {
        key: "sha256-" + base64.b64encode(bytes.fromhex(published[name])).decode()
        for key, name in artifacts.items()
    }
    if version == current["version"] and hashes == current["hashes"]:
        return
    require_update(probe)
    path.write_text(json.dumps({"version": version, "hashes": hashes}, indent=2) + "\n")


def libreoffice_version_key(version):
    return tuple(int(part) for part in version.split("."))


def update_libreoffice(path, probe=False):
    index = run(
        "curl",
        "-fsSL",
        "--retry",
        "2",
        "--retry-all-errors",
        "--max-time",
        "30",
        "https://download.documentfoundation.org/libreoffice/stable/",
    )
    versions = {
        match[1]
        for line in index.splitlines()
        if (match := re.search(r'href="(\d+\.\d+\.\d+)/"', line))
    }
    if not versions:
        raise ValueError("No LibreOffice stable release found")
    version = max(versions, key=libreoffice_version_key)
    if release_on_hold("libreoffice", version, probe=probe):
        return
    current = json.loads(path.read_text())
    if libreoffice_version_key(version) < libreoffice_version_key(current["version"]):
        return
    base = "https://download.documentfoundation.org/libreoffice/stable"
    artifacts = {
        "x86_64-linux": ("x86_64", f"LibreOffice_{version}_Linux_x86-64_deb.tar.gz"),
        "aarch64-linux": ("aarch64", f"LibreOffice_{version}_Linux_aarch64_deb.tar.gz"),
    }
    missing = []
    for system, (arch, name) in artifacts.items():
        try:
            listing = run(
                "curl", "-fsSL", "--retry", "2", "--retry-all-errors", "--max-time", "30",
                f"{base}/{version}/deb/{arch}/",
            )
        except subprocess.CalledProcessError:
            listing = ""
        if name not in listing:
            missing.append(system)
    if missing:
        wait_for_assets(probe, f"Waiting for {version} assets: {', '.join(missing)}")
        return
    if version == current["version"] and probe:
        return
    if version != current["version"]:
        require_update(probe)
    hashes = {}
    for system, (arch, name) in artifacts.items():
        published = run(
            "curl", "-fsSL", "--retry", "2", "--retry-all-errors", "--max-time", "30",
            f"{base}/{version}/deb/{arch}/{name}.sha256",
        )
        match = re.fullmatch(r"([0-9a-f]{64})\s+\*?(.+)", published.strip())
        if not match or match[2] != name:
            raise ValueError(f"Unexpected SHA-256 for {name}: {published!r}")
        hashes[system] = "sha256-" + base64.b64encode(bytes.fromhex(match[1])).decode()
    if version == current["version"] and hashes == current["hashes"]:
        return
    path.write_text(json.dumps({"version": version, "hashes": hashes}, indent=2) + "\n")


def update_dengshell(path, probe=False):
    release = latest("BitsFlowCloud/DengShell")
    tag = release["tag_name"]
    if not re.fullmatch(r"v\d+(?:\.\d+)+-build\.\d+", tag):
        raise ValueError(f"Unexpected DengShell release tag: {tag}")
    assets = {asset["name"]: asset for asset in release["assets"]}
    name = "DengShell-linux-x64.deb"
    if name not in assets:
        wait_for_assets(probe, f"Waiting for {tag} asset: {name}")
        return
    # Compare the published bytes even when the tag was reused.
    if not (assets[name].get("digest") or "").startswith("sha256:"):
        raise ValueError(f"Missing published SHA-256 for DengShell {tag}")
    source = {"tag": tag, "hash": digest(assets, name)}
    current = json.loads(path.read_text())
    if release_on_hold("dengshell", tag, probe=probe) or int(tag.rsplit(".", 1)[1]) < int(current["tag"].rsplit(".", 1)[1]):
        return
    if source != current:
        require_update(probe)
        path.write_text(json.dumps(source, indent=2) + "\n")


def version_key(version):
    return tuple(map(int, version.split(".")))


def release_version(release):
    tag = release["tag_name"]
    if not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        raise ValueError(f"Unexpected release tag: {tag}")
    return tag[1:]


def prerelease_key(version):
    match = re.match(r"(\d+)\.(\d+)\.(\d+)(?:[.-]([A-Za-z]+)[.-]?(\d+)?)?", version)
    if not match:
        raise ValueError(f"Unexpected version: {version}")
    major, minor, patch, label, number = match.groups()
    rank = {"alpha": 0, "beta": 1, "rc": 2, None: 3}.get(label.lower() if label else None, 2)
    return (int(major), int(minor), int(patch), rank, int(number or 0))


def newest_release(repo, pattern, key):
    releases = github(f"{repo}/releases?per_page=50")
    candidates = [
        release
        for release in releases
        if not release["draft"] and re.fullmatch(pattern, release["tag_name"])
    ]
    if not candidates:
        raise ValueError(f"No matching release for {repo}")
    return max(candidates, key=lambda release: key(release["tag_name"]))


def denial(text, probe=False):
    repo = "denialwm/denial"
    # Upstream marks its numbered releases as prereleases.
    release = max(
        (r for r in github(f"{repo}/releases?per_page=30")
         if re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", r["tag_name"])),
        key=lambda r: tuple(map(int, release_version(r).split("."))),
    )
    version = release_version(release)
    if release_on_hold("denial", release["tag_name"], probe=probe) or version_key(version) <= version_key(read_field(text, "version")):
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
    for version_tuple, revision, source_name in sorted(releases, reverse=True):
        version = ".".join(map(str, version_tuple))
        if release_on_hold("droidloom", f"{version}-{revision}"):
            continue
        bases = [
            int(match[1])
            for name in assets
            if (match := re.fullmatch(rf"droidloom-base-{re.escape(version)}-(\d+)-x86_64\.pkg\.tar\.zst", name))
            and name.replace("x86_64", "aarch64") in assets
        ]
        if bases:
            base_revision = max(bases)
            break
    else:
        wait_for_assets(probe, "Waiting for a complete release on both architectures")
        return text
    old = tuple(read_field(text, name) for name in ("version", "release", "baseRelease"))
    if (version_tuple, revision, base_revision) <= (version_key(old[0]), int(old[1]), int(old[2])):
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
        result = subprocess.run(["nix", "build", "--no-link", attr], stdout=log, stderr=log, text=True, timeout=1800)
        log.seek(0)
        output = log.read()
    match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", output)
    if result.returncode == 0 or not match:
        raise RuntimeError(f"Could not determine hash for {attr}:\n{output}")
    return match[1]


def flclash(path, text, probe=False):
    release = latest("chen08209/FlClash")
    version = release_version(release)
    if release_on_hold("flclash", release["tag_name"], probe=probe):
        return
    if version_key(version) <= version_key(read_field(text, "version")):
        return
    require_update(probe)
    fake = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
    original = text
    text = field(text, "version", version)
    try:
        for key, attr in (
            ("sourceHash", ".#flclash.src"),
            ("goVendorHash", ".#flclash.core.goModules"),
            ("helperCargoHash", ".#flclash.helper.cargoDeps"),
            ("rustApiCargoHash", ".#flclash.rustApi.cargoDeps"),
        ):
            path.write_text(field(text, key, fake))
            text = field(text, key, fake_hash_build(attr))
        path.write_text(text)
        source = run("nix", "build", "--no-link", "--print-out-paths", ".#flclash.src")
        nixpkgs = run("nix", "eval", "--raw", "--impure", "--expr",
                      "(builtins.getFlake (toString ./.)).inputs.nixpkgs.outPath")
        lock = run("nix", "run", f"{nixpkgs}#yq-go", "--", "-o=json", ".", str(Path(source) / "pubspec.lock"))
        with tempfile.TemporaryDirectory() as directory:
            temporary_lock = Path(directory) / "pubspec.lock.json"
            temporary_lock.write_text(lock + "\n")
            fetch_hashes = run("nix", "eval", "--raw", "--impure", "--expr",
                               f"(import {nixpkgs} {{}}).dart.fetchGitHashesScript")
            hashes = run("nix", "shell", f"{nixpkgs}#nix-prefetch-git", "--command",
                         sys.executable, fetch_hashes, "--input", str(temporary_lock))
        lock_json = json.dumps(json.loads(lock), indent=2, ensure_ascii=False) + "\n"
        hashes_json = json.dumps(json.loads(hashes), indent=2) + "\n"
    except BaseException:
        path.write_text(original)
        raise
    path.with_name("pubspec.lock.json").write_text(lock_json)
    path.with_name("git-hashes.json").write_text(hashes_json)


def update_dimcode(path, probe=False):
    repo = "arcships/dim"
    release = newest_release(
        repo, r"v\d+\.\d+\.\d+(?:-[A-Za-z]+\.\d+)?", lambda tag: prerelease_key(tag[1:])
    )
    version = release["tag_name"][1:]
    assets = {asset["name"]: asset for asset in release["assets"]}
    names = {
        "x86_64-linux": f"dimcode-linux-x64-{version}.tar.gz",
        "aarch64-linux": f"dimcode-linux-arm64-{version}.tar.gz",
        "aarch64-darwin": f"dimcode-darwin-arm64-{version}.tar.gz",
    }
    current = json.loads(path.read_text())
    if prerelease_key(version) < prerelease_key(current["version"]):
        return
    missing = sorted(set(names.values()) - assets.keys())
    if missing:
        wait_for_assets(probe, f"Waiting for {version} assets: {', '.join(missing)}")
        return
    hashes = {key: digest(assets, name) for key, name in names.items()}
    if version == current["version"] and hashes == current["hashes"]:
        return
    require_update(probe)
    path.write_text(json.dumps({"version": version, "hashes": hashes}, indent=2) + "\n")


def update_helium(path, probe=False):
    def number_key(tag):
        return tuple(int(part) for part in tag.split("."))

    repos = ("imputnet/helium-linux", "imputnet/helium-macos")
    releases = [newest_release(repo, r"\d+(?:\.\d+)+", number_key) for repo in repos]
    versions = {release["tag_name"] for release in releases}
    if len(versions) != 1:
        wait_for_assets(probe, f"Waiting for Helium releases to match: {', '.join(sorted(versions))}")
        return
    version = versions.pop()
    assets = {}
    for release in releases:
        assets.update({asset["name"]: asset for asset in release["assets"]})
    names = {
        "x86_64-linux": f"helium-{version}-x86_64_linux.tar.xz",
        "aarch64-linux": f"helium-{version}-arm64_linux.tar.xz",
        "aarch64-darwin": f"helium_{version}_arm64-macos.dmg",
    }
    current = json.loads(path.read_text())
    if number_key(version) < number_key(current["version"]):
        return
    missing = sorted(set(names.values()) - assets.keys())
    if missing:
        wait_for_assets(probe, f"Waiting for {version} assets: {', '.join(missing)}")
        return
    hashes = {key: digest(assets, name) for key, name in names.items()}
    if version == current["version"] and hashes == current["hashes"]:
        return
    require_update(probe)
    path.write_text(json.dumps({"version": version, "hashes": hashes}, indent=2) + "\n")


def doona(path, text, probe=False):
    repo = "Zakkaus/doona"
    release = newest_release(
        repo, r"v\d+\.\d+\.\d+(?:-[A-Za-z]+\.\d+)?", lambda tag: prerelease_key(tag[1:])
    )
    version = release["tag_name"][1:]
    if prerelease_key(version) <= prerelease_key(read_field(text, "version")):
        return
    require_update(probe)
    original = text
    text = field(text, "version", version)
    text = replace(
        text,
        r'(src = fetchFromGitHub \{[\s\S]*?hash = ")[^"]+(")',
        prefetched(f"https://github.com/{repo}/archive/v{version}.tar.gz", unpack=True)["hash"],
    )
    fake = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
    pnpm_pattern = r'(pnpmDeps = fetchPnpmDeps \{[\s\S]*?hash = ")[^"]+(")'
    text = replace(text, pnpm_pattern, fake)
    try:
        path.write_text(text)
        text = replace(text, pnpm_pattern, fake_hash_build(".#doona-web.pnpmDeps"))
        path.write_text(text)
    except BaseException:
        path.write_text(original)
        raise


def honk(path, text, probe=False):
    repo = "daeuniverse/honk"
    release = newest_release(
        repo, r"v\d+\.\d+\.\d+(?:[.-][A-Za-z]+[.-]\d+)?", lambda tag: prerelease_key(tag[1:])
    )
    version = release["tag_name"][1:]
    if prerelease_key(version) <= prerelease_key(read_field(text, "version")):
        return
    require_update(probe)
    original = text
    text = field(text, "version", version)
    text = replace(
        text,
        r'(src = fetchFromGitHub \{[\s\S]*?hash = ")[^"]+(")',
        prefetched(f"https://github.com/{repo}/archive/v{version}.tar.gz", unpack=True)["hash"],
    )
    fake = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
    ebpf_pattern = r'(cargoDeps = rustPlatform\.fetchCargoVendor \{[\s\S]*?hash = ")[^"]+(")'
    cargo_pattern = r'(\n  cargoHash = ")[^"]+(")'
    text = replace(text, ebpf_pattern, fake)
    text = replace(text, cargo_pattern, fake)
    try:
        path.write_text(text)
        text = replace(text, ebpf_pattern, fake_hash_build(".#honk-core.honk-ebpf.cargoDeps"))
        path.write_text(text)
        text = replace(text, cargo_pattern, fake_hash_build(".#honk-core.cargoDeps"))
        path.write_text(text)
    except BaseException:
        path.write_text(original)
        raise


PACKAGE_SOURCE_UPDATES = {"denial": denial, "droidloom": droidloom, "dingtalk-unwrapped": dingtalk}


def targets():
    pkgs = [
        name
        for name, entry in PACKAGES.items()
        if entry["updates"] is not None and not Path("pkgs", name, ".no-autoupdate").exists()
    ]
    configured = BINARY_RELEASES.keys() | PACKAGE_SOURCE_UPDATES.keys() | {
        "dengshell",
        "dimcode",
        "doona-web",
        "flclash",
        "helium",
        "honk-core",
        "librewolf",
        "libreoffice",
        "onekey-wallet",
        "steam-aarch64",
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
