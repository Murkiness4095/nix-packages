"""Plan CI builds and reject missing candidate outputs before starting runners."""

import json
import subprocess
import sys
from pathlib import Path

from package_catalog import PACKAGES

RUNNERS = {"x86_64-linux": "ubuntu-24.04", "aarch64-linux": "ubuntu-24.04-arm", "aarch64-darwin": "macos-15"}
X86, ARM, MAC = RUNNERS
LINUX = (X86, ARM)
ALL = tuple(RUNNERS)
NIXPAK = {
    "bottles": (X86,), "dingtalk": LINUX, "feishu": LINUX, "heroic": LINUX,
    "nheko": LINUX, "qq": LINUX, "telegram": LINUX, "vesktop": LINUX,
    "wechat": LINUX, "wechat-uos": LINUX,
}
DATA_OUTPUTS = {
    output: tuple(data["platforms"])
    for data in PACKAGES.values()
    for output in data.get("dataOutputs", [])
}
APPLICATIONS = {name: tuple(data["platforms"]) for name, data in PACKAGES.items()}
EXPECTED = APPLICATIONS | NIXPAK | DATA_OUTPUTS
PUBLIC_EXCLUSIONS = {name for name, data in PACKAGES.items() if not data.get("publicBuild", True)} | {
    "dingtalk", "feishu", "qq", "wechat", "wechat-uos",
}

NIXPAK_BUILDS = set(NIXPAK)
# Large source builds also use the per-repository GitHub Actions cache to keep
# CI fast. They are still published to Cachix for device substitution.
LARGE_CACHE_BUILDS = {"denial", "onekey-wallet"}
LOCAL_ONLY_BUILDS = {"kephal"}
RELATED_BUILDS = {
    name: {*data.get("relatedBuilds", []), *data.get("dataOutputs", [])}
    for name, data in PACKAGES.items()
}


def targets_for_changes(paths):
    selected = set()
    for path in paths:
        parts = Path(path).parts
        if len(parts) < 3:
            return "all"
        root, name = parts[:2]
        packages = {"pkgs": APPLICATIONS, "nixpak": NIXPAK}
        if name not in packages.get(root, {}):
            return "all"
        selected.add(name)
        selected.update(RELATED_BUILDS.get(name, ()))
    return ",".join(sorted(selected)) or "all"


def plan(exports, requested, systems=None):
    for system in RUNNERS:
        actual = set(exports[system])
        required = {name for name, systems in EXPECTED.items() if system in systems}
        if missing := sorted(required - actual):
            raise ValueError(f"Missing build targets ({', '.join(missing)}) on {system}")
        if unexpected := sorted(actual - required):
            raise ValueError(f"Unexpected build targets ({', '.join(unexpected)}) on {system}")

    systems = tuple(RUNNERS) if systems is None else tuple(systems)
    if unknown := sorted(set(systems) - RUNNERS.keys()):
        raise ValueError(f"Unknown systems: {', '.join(unknown)}")

    if requested == "nixpak":
        selected = set(NIXPAK)
    elif requested == "all":
        selected = set(EXPECTED)
    elif requested:
        selected = set(requested.split(","))
        if unknown := sorted(selected - EXPECTED.keys()):
            raise ValueError(f"Unknown build targets: {', '.join(unknown)}")
    else:
        selected = EXPECTED.keys() - PUBLIC_EXCLUSIONS
    selected -= LOCAL_ONLY_BUILDS
    if not selected:
        return {"include": []}

    rows = []
    for system in systems:
        runner = RUNNERS[system]
        names = selected.intersection(exports[system])
        for cache, group in (("public", names - NIXPAK_BUILDS - LARGE_CACHE_BUILDS),
                             ("nixpak", names & NIXPAK_BUILDS),
                             ("large", names & LARGE_CACHE_BUILDS)):
            if group:
                rows.append(dict(system=system, runner=runner, packages=" ".join(sorted(group)), cache=cache))
    if not rows:
        raise ValueError("No build targets selected")
    return {"include": rows}


def check_directories():
    for root, expected in (("pkgs", APPLICATIONS), ("nixpak", NIXPAK)):
        entries = {p.parent.name for p in Path(root).glob("*/default.nix")}
        if entries != expected.keys():
            missing = ", ".join(sorted(expected.keys() - entries))
            unknown = ", ".join(sorted(entries - expected.keys()))
            raise ValueError(f"{root}/ and the CI registry differ: missing [{missing}], unregistered [{unknown}]")


def check_metadata(exports):
    for system, packages in exports.items():
        for name, meta in packages.items():
            if name in APPLICATIONS:
                required = ["description", "homepage", "license"]
                if PACKAGES[name].get("mainProgram", True):
                    required.append("mainProgram")
                missing = [key for key in required if not meta[key]]
                if missing:
                    raise ValueError(f"{name} ({system}): missing metadata: {', '.join(missing)}")
                if set(meta["platforms"]) != set(EXPECTED[name]):
                    raise ValueError(f"{name} ({system}): meta.platforms does not match the CI registry")
            elif name in NIXPAK and not meta["mainProgram"]:
                raise ValueError(f"{name} ({system}): missing meta.mainProgram")


if __name__ == "__main__":
    check_directories()
    exports = json.loads(subprocess.check_output([
        "nix", "eval", "--json", "--no-update-lock-file", ".#packages", "--apply", """
          builtins.mapAttrs (_: builtins.mapAttrs (_: p: {
            description = p.meta.description or "";
            homepage = p.meta.homepage or "";
            mainProgram = p.meta.mainProgram or "";
            license = (p.meta.license or null) != null;
            platforms = p.meta.platforms or [];
          }))
        """,
    ]))
    args = [arg for arg in sys.argv[1:] if not arg.startswith("--systems=")]
    systems = next(
        (arg.removeprefix("--systems=").split(",") for arg in sys.argv[1:] if arg.startswith("--systems=")),
        None,
    )
    requested = args[0] if args else ""
    if not requested and len(args) > 1:
        changes = Path(args[1]).read_bytes().decode(errors="surrogateescape").split("\0")
        requested = targets_for_changes(path for path in changes if path)
    result = plan(exports, requested, systems)
    check_metadata(exports)
    print(json.dumps(result))
