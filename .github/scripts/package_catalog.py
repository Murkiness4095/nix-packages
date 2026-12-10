"""Read package registration shared by flake imports, CI and update planning."""

import json
import subprocess
from pathlib import Path


def load_packages():
    packages = json.loads(
        subprocess.check_output(
            ["nix", "eval", "--json", "--no-update-lock-file", ".#packageMetadata"],
            text=True,
        )
    )
    registered = set(packages)
    definitions = {path.parent.name for path in Path("pkgs").glob("*/default.nix")}
    if registered != definitions:
        raise ValueError(
            f"Package registrations differ from definitions: missing {sorted(definitions - registered)}, "
            f"unexpected {sorted(registered - definitions)}"
        )
    for name in sorted(registered):
        data = packages[name]
        platforms = data.get("platforms")
        if not isinstance(platforms, list) or not platforms or len(set(platforms)) != len(platforms):
            raise ValueError(f"{name}: provide a non-empty list of distinct platforms")
        if any(system not in {"x86_64-linux", "aarch64-linux", "aarch64-darwin"} for system in platforms):
            raise ValueError(f"{name}: unsupported platform")
        rule = data["updates"]
        if isinstance(rule, dict):
            if not rule.get("github") or not rule.get("assets"):
                raise ValueError(f"{name}: GitHub updates require a repository and asset names")
        elif rule not in ("custom", None):
            raise ValueError(f"{name}: use a GitHub rule, custom updater, or null to opt out")
        if rule is None and not Path("pkgs", name, ".no-autoupdate").exists():
            raise ValueError(
                f"{name}: automatic updates are the default; "
                f"add pkgs/{name}/.no-autoupdate only when explicitly requested"
            )
    return packages


PACKAGES = load_packages()
