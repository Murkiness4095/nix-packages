import base64
import json
import os
import runpy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


updater = runpy.run_path(Path(__file__).with_name("update-packages.py"))


class UpdateTests(unittest.TestCase):
    def test_release_version_accepts_bare_and_prefixed_tags(self):
        release_version = updater["release_version"]
        self.assertEqual(release_version({"tag_name": "v1.2.3"}), "1.2.3")
        self.assertEqual(release_version({"tag_name": "3.7.2"}), "3.7.2")
        with self.assertRaises(ValueError):
            release_version({"tag_name": "nightly"})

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

    def test_libreoffice_tracks_stable_index_and_platform_hashes(self):
        update = updater["update_libreoffice"]
        index = "\n".join(
            f'<a href="{version}/">{version}/</a>'
            for version in ("25.8.7", "26.8.3", "26.2.7")
        )
        arch = {"x86_64-linux": "x86_64", "aarch64-linux": "aarch64"}
        names = {
            "x86_64-linux": "LibreOffice_26.8.3_Linux_x86-64_deb.tar.gz",
            "aarch64-linux": "LibreOffice_26.8.3_Linux_aarch64_deb.tar.gz",
        }
        hex_hashes = {system: f"{index:02x}" * 32 for index, system in enumerate(names, 1)}
        hashes = {
            system: "sha256-" + base64.b64encode(bytes.fromhex(value)).decode()
            for system, value in hex_hashes.items()
        }

        def fake_run(*args):
            url = args[-1]
            if url.endswith("/stable/"):
                return index
            for system, name in names.items():
                if url.endswith(f"/{name}.sha256"):
                    return f"{hex_hashes[system]}  {name}"
                if url.endswith(f"/deb/{arch[system]}/"):
                    return name
            raise AssertionError(url)

        with tempfile.TemporaryDirectory() as directory, patch.dict(update.__globals__, run=fake_run):
            path = Path(directory) / "sources.json"
            old = {"version": "26.8.2", "hashes": dict.fromkeys(hashes, "sha256-old")}
            path.write_text(json.dumps(old))
            with self.assertRaises(updater["UpdateAvailable"]):
                update(path, probe=True)
            self.assertEqual(json.loads(path.read_text()), old)
            update(path)
            self.assertEqual(
                json.loads(path.read_text()),
                {"version": "26.8.3", "hashes": hashes},
            )

    def test_libreoffice_waits_for_both_platform_assets(self):
        update = updater["update_libreoffice"]
        index = '<a href="26.8.3/">26.8.3/</a>'

        def fake_run(*args):
            url = args[-1]
            if url.endswith("/stable/"):
                return index
            if "aarch64" in url:
                return "<html>nothing published yet</html>"
            return "LibreOffice_26.8.3_Linux_x86-64_deb.tar.gz"

        with tempfile.TemporaryDirectory() as directory, patch.dict(update.__globals__, run=fake_run):
            path = Path(directory) / "sources.json"
            path.write_text(json.dumps({"version": "26.8.2", "hashes": {}}))
            with self.assertRaisesRegex(updater["UpdateDeferred"], "aarch64-linux"):
                update(path, probe=True)
            self.assertEqual(json.loads(path.read_text())["version"], "26.8.2")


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

    def test_incomplete_droidloom_release_keeps_current_pin(self):
        update = updater["droidloom"]
        assets = [
            {"name": f"droidloom-{kind}-9.0.0-1-x86_64.pkg.tar.zst"}
            for kind in ("image", "runtime")
        ]
        with patch.dict(update.__globals__, github=lambda _: {"assets": assets}):
            with self.assertRaisesRegex(updater["UpdateDeferred"], "complete release"):
                update("current", probe=True)
            self.assertEqual(update("current"), "current")

    def test_droidloom_updates_binary_assets(self):
        update = updater["droidloom"]
        assets = [
            {"name": f"droidloom-{kind}-9.0.0-1-x86_64.pkg.tar.zst", "digest": "sha256:" + "11" * 32}
            for kind in ("runtime", "image")
        ] + [
            {"name": "droidloom-base-9.0.0-2-x86_64.pkg.tar.zst", "digest": "sha256:" + "22" * 32},
            {"name": "droidloom-gapps-4.9.20260709-2-x86_64.pkg.tar.zst", "digest": "sha256:" + "33" * 32},
        ]
        original = """  version = "0.1.0";
  release = "67";
  baseRelease = "49";
  gappsVersion = "4.9.20260513";
  gappsRelease = "49";
  assets = {
    x86_64-linux = {
      arch = "x86_64";
      runtime = "aa";
      image = "bb";
      base = "cc";
      gapps = "dd";
    };
  };
"""
        with patch.dict(update.__globals__, github=lambda _: {"assets": assets}):
            updated = update(original)
        for expected in (
            'version = "9.0.0"',
            'release = "1"',
            'baseRelease = "2"',
            'gappsVersion = "4.9.20260709"',
            'gappsRelease = "2"',
            f'runtime = "{"11" * 32}"',
            f'image = "{"11" * 32}"',
            f'base = "{"22" * 32}"',
            f'gapps = "{"33" * 32}"',
        ):
            self.assertIn(expected, updated)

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
            fake_hash_build=build, run=lambda *args: next(outputs),
            release_on_hold=lambda *args, **kwargs: False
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

    def test_prerelease_versions_order_before_final(self):
        key = updater["prerelease_key"]
        self.assertLess(key("0.1.0-alpha.34"), key("0.1.0-beta.1"))
        self.assertLess(key("0.1.0-beta.1"), key("0.1.0-rc.8"))
        self.assertLess(key("0.1.0-rc.8"), key("0.1.0"))
        self.assertLess(key("0.1.0"), key("0.2.0"))
        self.assertLess(key("0.0.1.beta.84"), key("0.1.0-beta.7"))

    def test_dimcode_tracks_prereleases_and_ignores_downgrades(self):
        update = updater["update_dimcode"]
        version = "0.2.0-alpha.1"
        release = {
            "tag_name": f"v{version}",
            "assets": [
                {"name": f"dimcode-linux-x64-{version}.tar.gz", "digest": "sha256:" + "11" * 32},
                {"name": f"dimcode-linux-arm64-{version}.tar.gz", "digest": "sha256:" + "22" * 32},
                {"name": f"dimcode-darwin-arm64-{version}.tar.gz", "digest": "sha256:" + "33" * 32},
            ],
        }
        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__, newest_release=lambda *args: release
        ):
            path = Path(directory) / "sources.json"
            path.write_text(json.dumps({"version": version, "hashes": {"x86_64-linux": "old"}}))
            with self.assertRaises(updater["UpdateAvailable"]):
                update(path, probe=True)
            self.assertEqual(json.loads(path.read_text())["hashes"], {"x86_64-linux": "old"})
            update(path)
            data = json.loads(path.read_text())
            self.assertEqual(data["version"], version)
            self.assertNotEqual(data["hashes"]["x86_64-linux"], "old")
            path.write_text(json.dumps({"version": "0.2.0-alpha.2", "hashes": data["hashes"]}))
            update(path)
            self.assertEqual(json.loads(path.read_text())["version"], "0.2.0-alpha.2")

    def test_helium_requires_matching_linux_and_macos_releases(self):
        update = updater["update_helium"]
        version = "0.24.0"
        linux = {
            "tag_name": version,
            "assets": [
                {"name": f"helium-{version}-x86_64_linux.tar.xz", "digest": "sha256:" + "11" * 32},
                {"name": f"helium-{version}-arm64_linux.tar.xz", "digest": "sha256:" + "22" * 32},
            ],
        }
        macos = {
            "tag_name": version,
            "assets": [
                {"name": f"helium_{version}_arm64-macos.dmg", "digest": "sha256:" + "33" * 32}
            ],
        }
        releases = {"imputnet/helium-linux": linux, "imputnet/helium-macos": macos}
        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__, newest_release=lambda repo, *args: releases[repo]
        ):
            path = Path(directory) / "sources.json"
            path.write_text(json.dumps({"version": "0.23.1.1", "hashes": {}}))
            update(path)
            self.assertEqual(json.loads(path.read_text())["version"], version)
            macos["tag_name"] = "0.23.9"
            path.write_text(json.dumps({"version": version, "hashes": {}}))
            with self.assertRaises(updater["UpdateDeferred"]):
                update(path, probe=True)

    def test_thorium_uses_newest_release_with_linux_asset(self):
        update = updater["update_thorium"]
        releases = [
            {"tag_name": "M158.0.8127.41", "assets": []},
            {
                "tag_name": "M138.0.7204.303",
                "assets": [
                    {
                        "name": "thorium-browser_138.0.7204.303_AVX2.deb",
                        "digest": "sha256:" + "44" * 32,
                    }
                ],
            },
            {
                "tag_name": "M130.0.6723.174",
                "assets": [
                    {
                        "name": "thorium-browser_130.0.6723.174_AVX2.deb",
                        "digest": "sha256:" + "55" * 32,
                    }
                ],
            },
        ]
        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__, run=lambda *args: json.dumps(releases)
        ):
            path = Path(directory) / "sources.json"
            path.write_text(
                json.dumps(
                    {
                        "version": "130.0.6723.174",
                        "tag": "M130.0.6723.174",
                        "asset": "thorium-browser_130.0.6723.174_AVX2.deb",
                        "hash": "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
                    }
                )
            )
            update(path)
            data = json.loads(path.read_text())
            self.assertEqual(data["version"], "138.0.7204.303")
            self.assertEqual(data["tag"], "M138.0.7204.303")
            path.write_text(json.dumps({"version": data["version"], "hash": data["hash"]}))
            for release in releases:
                release["assets"] = []
            with self.assertRaises(updater["UpdateDeferred"]):
                update(path, probe=True)

    def test_doona_restores_original_on_failure(self):
        update = updater["doona"]
        original = (Path("pkgs/doona-web") / "package.nix").read_text()
        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__,
            newest_release=lambda *args: {"tag_name": "v99.0.0"},
            prefetched=lambda *args, **kwargs: {"hash": "sha256-src"},
            fake_hash_build=lambda attr: "sha256-pnpm",
        ):
            path = Path(directory) / "package.nix"
            path.write_text(original)
            update(path, original)
            text = path.read_text()
            self.assertIn('version = "99.0.0"', text)
            self.assertIn('hash = "sha256-src"', text)
            self.assertIn('hash = "sha256-pnpm"', text)
            path.write_text(original)
            with patch.dict(
                update.__globals__,
                fake_hash_build=lambda attr: (_ for _ in ()).throw(RuntimeError("failed")),
            ):
                with self.assertRaisesRegex(RuntimeError, "failed"):
                    update(path, original)
            self.assertEqual(path.read_text(), original)

    def test_honk_refreshes_both_cargo_hashes(self):
        update = updater["honk"]
        original = (Path("pkgs/honk-core") / "package.nix").read_text()
        attrs = []

        def build(attr):
            attrs.append(attr)
            return f"sha256-{len(attrs)}"

        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__,
            newest_release=lambda *args: {"tag_name": "v99.0.0"},
            prefetched=lambda *args, **kwargs: {"hash": "sha256-src"},
            fake_hash_build=build,
        ):
            path = Path(directory) / "package.nix"
            path.write_text(original)
            update(path, original)
            self.assertEqual(attrs, [".#honk-core.honk-ebpf.cargoDeps", ".#honk-core.cargoDeps"])
            text = path.read_text()
            self.assertIn('version = "99.0.0"', text)
            self.assertIn('hash = "sha256-src"', text)
            self.assertIn('hash = "sha256-1"', text)
            self.assertIn('cargoHash = "sha256-2"', text)

    def test_tine_refreshes_source_lock_and_hashes(self):
        update = updater["tine"]
        original = """  {
    packages.tine =
      let
        version = "0.9.3";
        srcHash = "sha256-old-src";
        npmDepsHash = "sha256-old-npm";
      in
      pkgs.rustPlatform.buildRustPackage (finalAttrs: {
        cargoLock = {
          lockFile = ./Cargo.lock;
          outputHashes = {
            "lsdoc-0.5.11" = "sha256-old-lsdoc";
          };
        };
      });
  }
"""
        lock = (
            '[[package]]\nname = "lsdoc"\nversion = "0.6.0"\n'
            'source = "git+https://github.com/martinkoutecky/lsdoc?tag=v0.6.0#0123456789abcdef"\n'
        )

        def fake_run(*args):
            if args[0] == "curl":
                return lock.rstrip("\n")
            if args[:2] == ("nix", "eval"):
                return "/nix/store/lsdoc-checkout"
            if args[:3] == ("nix", "hash", "path"):
                return "sha256-new-lsdoc"
            raise AssertionError(args)

        with tempfile.TemporaryDirectory() as directory, patch.dict(
            update.__globals__,
            latest=lambda repo: {"tag_name": "v0.10.0"},
            prefetched=lambda url, unpack=False: {"hash": "sha256-new-src"},
            fake_hash_build=lambda attr: "sha256-new-npm",
            run=fake_run,
        ):
            path = Path(directory) / "pkgs/tine/default.nix"
            path.parent.mkdir(parents=True)
            path.write_text(original)
            lock_path = path.parent / "Cargo.lock"
            lock_path.write_text("old lock\n")
            cwd = Path.cwd()
            os.chdir(directory)
            try:
                with self.assertRaises(updater["UpdateAvailable"]):
                    update(original, probe=True)
                self.assertEqual(path.read_text(), original)
                self.assertEqual(lock_path.read_text(), "old lock\n")
                text = update(original)
            finally:
                os.chdir(cwd)
            self.assertIn('version = "0.10.0"', text)
            self.assertIn('srcHash = "sha256-new-src"', text)
            self.assertIn('npmDepsHash = "sha256-new-npm"', text)
            self.assertIn('"lsdoc-0.6.0" = "sha256-new-lsdoc"', text)
            self.assertEqual(lock_path.read_text(), lock)


if __name__ == "__main__":
    unittest.main()
