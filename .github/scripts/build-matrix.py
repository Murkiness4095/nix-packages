"""Plan CI builds and reject missing candidate outputs before starting runners."""

import json
import subprocess
import sys
from pathlib import Path

RUNNERS = {"x86_64-linux": "ubuntu-24.04", "aarch64-linux": "ubuntu-24.04-arm", "aarch64-darwin": "macos-15"}
X86, ARM, MAC = RUNNERS
LINUX = (X86, ARM)
ALL = tuple(RUNNERS)
NIXPAK = {
    "bottles": (X86,), "dingtalk": LINUX, "feishu": LINUX, "heroic": LINUX,
    "nheko": LINUX, "qq": LINUX, "telegram": LINUX, "vesktop": LINUX,
    "wechat": LINUX, "wechat-uos": LINUX,
}
DATA_OUTPUTS = {"droidloom-gapps": LINUX}
APPLICATIONS = {
    "brave-origin": ALL, "denial": LINUX, "dengshell": (X86,), "dingtalk-unwrapped": ALL,
    "droidloom": LINUX, "dux-edit": LINUX, "flclash": LINUX, "hyprism": (X86, MAC),
    "kephal": ALL, "oh-my-pi": ALL,
    "omp-gui": (X86, MAC),
    "omp-studio": (X86, MAC), "onekey-wallet": LINUX, "steam-aarch64": (ARM,),
}
EXPECTED = APPLICATIONS | NIXPAK | DATA_OUTPUTS
PUBLIC_EXCLUSIONS = {"steam-aarch64", "dingtalk", "dingtalk-unwrapped", "feishu", "qq", "wechat", "wechat-uos"}


def plan(exports, requested):
    for system in RUNNERS:
        actual = set(exports[system])
        required = {name for name, systems in EXPECTED.items() if system in systems}
        if missing := sorted(required - actual):
            raise ValueError(f"Missing build targets ({', '.join(missing)}) on {system}")
        if unexpected := sorted(actual - required):
            raise ValueError(f"Unexpected build targets ({', '.join(unexpected)}) on {system}")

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
    rows = []
    for system, runner in RUNNERS.items():
        names = selected.intersection(exports[system])
        if names:
            rows.append(dict(system=system, runner=runner, packages=" ".join(sorted(names))))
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
                missing = [key for key in ("description", "homepage", "mainProgram", "license") if not meta[key]]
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
    result = plan(exports, sys.argv[1])
    check_metadata(exports)
    print(json.dumps(result))
