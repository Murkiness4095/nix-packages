"""Shared helpers for package update probes."""

import base64
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path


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

def release_on_hold(package, identity, *, probe=False):
    path = Path(".github/update-holds.json")
    holds = json.loads(path.read_text()) if path.exists() else {}
    entries = holds.get(package, {})
    reason = entries.get(identity, entries.get("*"))
    if reason:
        wait_for_assets(probe, f"Holding {package} {identity}: {reason}")
    return bool(reason)


def version_key(version):
    return tuple(map(int, version.split(".")))


def release_version(release):
    tag = release["tag_name"]
    match = re.fullmatch(r"v?(\d+\.\d+\.\d+)", tag)
    if not match:
        raise ValueError(f"Unexpected release tag: {tag}")
    return match[1]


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


def fake_hash_build(attr):
    with tempfile.TemporaryFile(mode="w+") as log:
        result = subprocess.run(["nix", "build", "--no-link", attr], stdout=log, stderr=log, text=True, timeout=1800)
        log.seek(0)
        output = log.read()
    match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", output)
    if result.returncode == 0 or not match:
        raise RuntimeError(f"Could not determine hash for {attr}:\n{output}")
    return match[1]

