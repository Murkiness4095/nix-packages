"""Plan CI builds and reject missing candidate outputs before starting runners."""

import json
import subprocess
import sys
from pathlib import Path

RUNNERS = {"x86_64-linux": "ubuntu-24.04", "aarch64-linux": "ubuntu-24.04-arm", "aarch64-darwin": "macos-15"}
LINUX = list(RUNNERS)[:2]
ALL = list(RUNNERS)
EXPECTED = {
    "brave-origin": ALL, "denial": LINUX, "dingtalk": LINUX,
    "dingtalk-unwrapped": ALL, "droidloom": LINUX, "droidloom-gapps": LINUX,
    "oh-my-pi": ALL, "omp-gui": [ALL[0], ALL[2]], "omp-studio": [ALL[0], ALL[2]],
    "onekey-wallet": LINUX, "steam-aarch64": [ALL[1]],
}
PUBLIC_EXCLUSIONS = {"steam-aarch64", "dingtalk", "dingtalk-unwrapped", "feishu", "qq", "wechat", "wechat-uos"}


def plan(exports, requested, wrappers):
    expected = EXPECTED | {name: LINUX if name != "bottles" else LINUX[:1] for name in wrappers}
    selected = ({*expected} if requested == "all" else set(wrappers) if requested == "nixpak"
                else set(requested.split(",")) if requested else set())
    if requested == "nixpak" and not selected:
        raise ValueError("No NixPak wrappers found")
    for name in sorted(selected):
        systems = expected.get(name, [system for system in RUNNERS if name in exports[system]])
        if not systems:
            raise ValueError(f"Unknown build target: {name}")
        for system in systems:
            if name not in exports[system]:
                raise ValueError(f"Missing build target: {name} ({system})")
    rows = []
    for system, runner in RUNNERS.items():
        names = set(exports[system])
        if requested not in ("", "all"):
            names &= selected
        elif not requested:
            names -= PUBLIC_EXCLUSIONS
        if names:
            rows.append(dict(system=system, runner=runner, packages=" ".join(sorted(names))))
    if not rows:
        raise ValueError("No build targets selected")
    return {"include": rows}


if __name__ == "__main__":
    exports = json.loads(subprocess.check_output([
        "nix", "eval", "--json", "--no-update-lock-file", ".#packages",
        "--apply", "builtins.mapAttrs (_: builtins.attrNames)",
    ]))
    wrappers = [p.parent.name for p in Path("pkgs/nixpak").glob("*/default.nix")]
    print(json.dumps(plan(exports, sys.argv[1], wrappers)))
