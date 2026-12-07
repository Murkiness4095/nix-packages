"""Check installed launchers against the declared package and desktop entry."""

import configparser
import os
import shlex
import sys
from pathlib import Path

from package_catalog import PACKAGES


def check(package, system, program, outputs):
    if package == "dingtalk-unwrapped" and system.endswith("-linux"):
        for output in outputs:
            files = output / "opt/apps/com.alibabainc.dingtalk/files"
            if (files / "version").is_file():
                version = (files / "version").read_text().strip()
                if any(
                    os.access(files / version / name, os.X_OK)
                    for name in ("com.alibabainc.dingtalk", "DingTalk")
                ):
                    return
        raise ValueError("DingTalk vendor executable is missing")
    candidates = [output for output in outputs if os.access(output / "bin" / program, os.X_OK)]
    if len(candidates) != 1:
        raise ValueError(f"{package}: expected one executable bin/{program} in the package outputs")

    desktop_id = PACKAGES[package].get("linuxDesktop")
    if not desktop_id or not system.endswith("-linux"):
        return
    output = candidates[0]
    desktop = output / "share" / "applications" / f"{desktop_id}.desktop"
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    with desktop.open() as stream:
        parser.read_file(stream)
    entry = parser["Desktop Entry"]
    executable = Path(shlex.split(entry["Exec"])[0])
    if executable not in (Path(program), output / "bin" / program):
        raise ValueError(f"{desktop}: Exec does not launch {program}")

    icon = Path(entry["Icon"])
    if icon.is_absolute():
        paths = [icon]
    else:
        paths = [
            candidate
            for output in outputs
            for directory in (output / "share/icons", output / "share/pixmaps")
            for candidate in directory.rglob(f"{icon.name}.*")
            if candidate.suffix in (".png", ".svg", ".xpm")
        ]
    if not any(path.is_file() and path.stat().st_size for path in paths):
        raise ValueError(f"{desktop}: icon {icon} is missing or empty")


if __name__ == "__main__":
    package, system, program, paths_file = sys.argv[1:]
    check(package, system, program, [Path(line) for line in Path(paths_file).read_text().splitlines()])
