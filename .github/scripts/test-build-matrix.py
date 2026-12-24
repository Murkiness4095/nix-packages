import runpy
import tempfile
import unittest
from pathlib import Path


matrix = runpy.run_path(Path(__file__).with_name("build-matrix.py"))
plan = matrix["plan"]


class BuildMatrixTests(unittest.TestCase):
    def setUp(self):
        self.exports = {
            system: [name for name, systems in matrix["EXPECTED"].items() if system in systems]
            for system in matrix["RUNNERS"]
        }

    def test_public_build_rejects_missing_supported_output(self):
        self.exports["aarch64-darwin"].remove("brave-origin")
        with self.assertRaisesRegex(ValueError, "brave-origin.*aarch64-darwin"):
            plan(self.exports, "")

    def test_public_build_rejects_export_on_unsupported_system(self):
        self.exports["x86_64-linux"].append("steam-aarch64")
        with self.assertRaisesRegex(ValueError, "steam-aarch64.*x86_64-linux"):
            plan(self.exports, "")

    def test_single_platform_package_uses_only_that_runner(self):
        rows = plan(self.exports, "steam-aarch64")["include"]
        self.assertEqual([(r["system"], r["packages"]) for r in rows], [("aarch64-linux", "steam-aarch64")])

    def test_system_filter_limits_rows(self):
        rows = plan(self.exports, "", ("x86_64-linux", "aarch64-linux"))["include"]
        self.assertEqual({r["system"] for r in rows}, {"x86_64-linux", "aarch64-linux"})
        rows = plan(self.exports, "", ("aarch64-darwin",))["include"]
        self.assertEqual({r["system"] for r in rows}, {"aarch64-darwin"})

    def test_system_filter_rejects_unknown_system(self):
        with self.assertRaisesRegex(ValueError, "Unknown systems: x86_64-darwin"):
            plan(self.exports, "", ("x86_64-darwin",))

    def test_nixpak_build_excludes_unwrapped_packages(self):
        rows = plan(self.exports, "nixpak")["include"]
        self.assertEqual([r["system"] for r in rows], ["x86_64-linux", "aarch64-linux"])
        self.assertIn("dingtalk", rows[0]["packages"].split())
        self.assertNotIn("dingtalk-unwrapped", rows[0]["packages"].split())


    def test_package_pr_selects_related_outputs(self):
        select = matrix["targets_for_changes"]
        self.assertEqual(select(["pkgs/dingtalk-unwrapped/default.nix", "pkgs/hyprism/sources.json"]),
                         "dingtalk,dingtalk-unwrapped,hyprism")

    def test_shared_or_unknown_changes_keep_full_build(self):
        select = matrix["targets_for_changes"]
        for path in ("flake.lock", "pkgs/default.nix", "nixpak/common.nix", "modules/flclash.nix",
                     "pkgs/unknown/default.nix"):
            with self.subTest(path=path):
                self.assertEqual(select([path]), "all")


    def test_nixpak_has_an_isolated_cache_row(self):
        rows = plan(self.exports, "dingtalk,flclash")["include"]
        for system in ("x86_64-linux", "aarch64-linux"):
            groups = {row["cache"]: row["packages"] for row in rows if row["system"] == system}
            self.assertEqual(groups, {"public": "flclash", "nixpak": "dingtalk"})

    def test_large_packages_have_an_isolated_ci_cache_row(self):
        rows = plan(self.exports, "denial,kephal,onekey-wallet,flclash")["include"]
        groups = {row["cache"]: row["packages"] for row in rows if row["system"] == "x86_64-linux"}
        self.assertEqual(groups, {"public": "flclash", "large": "denial onekey-wallet"})


    def test_kephal_is_local_only(self):
        requested = matrix["targets_for_changes"](["pkgs/kephal/default.nix"])
        self.assertEqual(requested, "kephal")
        self.assertEqual(plan(self.exports, requested), {"include": []})
        for selection in ("", "all"):
            for row in plan(self.exports, selection)["include"]:
                self.assertNotIn("kephal", row["packages"].split())

    def test_desktop_smoke_check_requires_launcher_and_icon(self):
        script = Path(__file__).with_name("check-installed-package.py")
        check = runpy.run_path(script)["check"]
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            executable = output / "bin/dengshell"
            executable.parent.mkdir()
            executable.touch(mode=0o755)
            desktop = output / "share/applications/dengshell.desktop"
            desktop.parent.mkdir(parents=True)
            desktop.write_text("[Desktop Entry]\nExec=dengshell %U\nIcon=dengshell\n")
            with self.assertRaisesRegex(ValueError, "icon dengshell is missing"):
                check("dengshell", "x86_64-linux", "dengshell", [output])
            icon = output / "share/icons/hicolor/256x256/apps/dengshell.png"
            icon.parent.mkdir(parents=True)
            icon.write_bytes(b"fixture")
            check("dengshell", "x86_64-linux", "dengshell", [output])


if __name__ == "__main__":
    unittest.main()
