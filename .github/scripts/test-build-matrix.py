import runpy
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
        self.exports["aarch64-darwin"].remove("oh-my-pi")
        with self.assertRaisesRegex(ValueError, "oh-my-pi.*aarch64-darwin"):
            plan(self.exports, "")

    def test_public_build_rejects_export_on_unsupported_system(self):
        self.exports["x86_64-linux"].append("steam-aarch64")
        with self.assertRaisesRegex(ValueError, "steam-aarch64.*x86_64-linux"):
            plan(self.exports, "")

    def test_single_platform_package_uses_only_that_runner(self):
        rows = plan(self.exports, "steam-aarch64")["include"]
        self.assertEqual([(r["system"], r["packages"]) for r in rows], [("aarch64-linux", "steam-aarch64")])

    def test_nixpak_build_excludes_unwrapped_packages(self):
        rows = plan(self.exports, "nixpak")["include"]
        self.assertEqual([r["system"] for r in rows], ["x86_64-linux", "aarch64-linux"])
        self.assertIn("dingtalk", rows[0]["packages"].split())
        self.assertNotIn("dingtalk-unwrapped", rows[0]["packages"].split())


if __name__ == "__main__":
    unittest.main()
