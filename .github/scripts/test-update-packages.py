import base64
import json
import runpy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


updater = runpy.run_path(Path(__file__).with_name("update-packages.py"))


class UpdateTests(unittest.TestCase):
    def test_librewolf_tracks_stable_codeberg_release_and_published_checksums(self):
        update = updater["update_librewolf"]
        releases = [
            {"tag_name": "162.0-1", "prerelease": True, "draft": False},
            {"tag_name": "161.0.1-1", "prerelease": False, "draft": False},
            {"tag_name": "160.0.1-1", "prerelease": False, "draft": False},
        ]
        names = {
            "linux-x86_64": "librewolf-161.0.1-1-linux-x86_64-appimage.AppImage",
            "linux-arm64": "librewolf-161.0.1-1-linux-arm64-appimage.AppImage",
            "macos-arm64": "librewolf-161.0.1-1-macos-arm64-package.dmg",
        }
        hex_hashes = {key: f"{index:02x}" * 32 for index, key in enumerate(names, 1)}
        sums = "\n".join(f"{hex_hashes[key]}  {name}" for key, name in names.items()) + "\n"

        def fake_run(*args):
            return json.dumps(releases) if "codeberg.org" in args[-1] else sums

        platforms = ("x86_64-linux", "aarch64-linux", "aarch64-darwin")
        with tempfile.TemporaryDirectory() as directory, patch.dict(update.__globals__, run=fake_run):
            path = Path(directory) / "sources.json"
            old = {"version": "159.0.1-1", "hashes": dict.fromkeys(platforms, "sha256-old")}
            path.write_text(json.dumps(old))
            with self.assertRaises(updater["UpdateAvailable"]):
                update(path, probe=True)
            self.assertEqual(json.loads(path.read_text()), old)
            update(path)
            data = json.loads(path.read_text())
            self.assertEqual(data["version"], "161.0.1-1")
            self.assertEqual(
                data["hashes"]["x86_64-linux"],
                "sha256-" + base64.b64encode(bytes.fromhex(hex_hashes["linux-x86_64"])).decode(),
            )
            path.write_text(json.dumps({"version": "162.0-1", "hashes": {}}))
            update(path)
            self.assertEqual(json.loads(path.read_text())["version"], "162.0-1")


    def test_binary_update_ignores_downgrades_and_detects_reuploads(self):
        update = updater["update_binary"]
        tag = "4.0.0"
        digest = "sha256:" + "ab" * 32
        assets = [
            {"name": f"Hyprism-linux-x64-{tag}.AppImage", "digest": digest},
            {"name": f"Hyprism-mac-arm64-{tag}.dmg", "digest": digest},
        ]
        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__, latest=lambda _: {"tag_name": f"v{tag}", "assets": assets}
        ):
            path = Path(directory) / "sources.json"
            old_hashes = {"appimage": "old-linux", "dmg": "old-mac"}
            path.write_text(json.dumps({"version": "4.0.1", "hashes": old_hashes}))
            update("hyprism", path)
            self.assertEqual(json.loads(path.read_text())["version"], "4.0.1")
            path.write_text(json.dumps({"version": tag, "hashes": old_hashes}))
            with self.assertRaises(updater["UpdateAvailable"]):
                update("hyprism", path, probe=True)
            self.assertEqual(json.loads(path.read_text())["hashes"], old_hashes)
            update("hyprism", path)
            self.assertNotEqual(json.loads(path.read_text())["hashes"], old_hashes)
            update("hyprism", path, probe=True)

    def test_incomplete_droidloom_release_keeps_current_source(self):
        update = updater["droidloom"]
        assets = [{"name": "droidloom-source-9.0.0-1.tar.gz"}] + [
            {"name": f"droidloom-{kind}-9.0.0-1-{arch}.pkg.tar.zst"}
            for kind in ("image", "runtime")
            for arch in ("x86_64", "aarch64")
        ]
        with patch.dict(update.__globals__, github=lambda _: {"assets": assets}):
            with self.assertRaisesRegex(updater["UpdateDeferred"], "complete release"):
                update("current source", probe=True)
            self.assertEqual(update("current source"), "current source")

    def test_probe_summary_keeps_deferred_releases_out_of_matrix(self):
        probe = updater["probe_package"]

        def simulate(package, probe):
            if package == "held":
                raise updater["UpdateDeferred"]("Waiting for an asset")
            if package == "new":
                raise updater["UpdateAvailable"]
            if package == "error":
                raise TimeoutError("metadata request timed out")

        with patch.dict(probe.__globals__, main=simulate):
            self.assertEqual(probe("held"), (False, "Waiting for an asset"))
            self.assertEqual(probe("new"), (True, "Scheduled for update"))
            self.assertTrue(probe("error")[0])
            self.assertEqual(probe("unchanged"), (False, "No candidate changes"))

    def test_flclash_refreshes_four_hashes_and_restores_on_failure(self):
        update = updater["flclash"]
        original = (Path("pkgs/flclash") / "package.nix").read_text()
        outputs = iter(("/nix/store/source", "/nix/store/nixpkgs", '{"packages": {}}', "/tool.py", "{}"))
        attrs = []
        def build(attr):
            attrs.append(attr)
            return f"sha256-test-{len(attrs)}"

        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__, latest=lambda _: {"tag_name": "v99.0.0"},
            fake_hash_build=build, run=lambda *args: next(outputs)
        ):
            path = Path(directory) / "package.nix"
            path.write_text(original)
            update(path, original)
            self.assertEqual(len(set(attrs)), 4)
            self.assertIn('rustApiCargoHash = "sha256-test-4"', path.read_text())
            self.assertEqual(json.loads(path.with_name("pubspec.lock.json").read_text()), {"packages": {}})
            with patch.dict(update.__globals__, run=lambda *args: (_ for _ in ()).throw(RuntimeError("failed"))):
                with self.assertRaisesRegex(RuntimeError, "failed"):
                    update(path, original)
            self.assertEqual(path.read_text(), original)


if __name__ == "__main__":
    unittest.main()
