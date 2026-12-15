#!/usr/bin/env python3
# INPUT:  Synthetic ARM64 ELF fixtures and the adjacent Rudroid audit tools
# OUTPUT: Opt-in media staging and refusal of unknown Players
# POS:    Shared package selection regression with no mounts or private game files
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock


REPO = Path(__file__).resolve().parents[1]
RUDROID = Path(os.environ.get("RUDROID_SOURCE", REPO.parent / "rudroid")).resolve()
SCRIPTS = RUDROID / "crates/scripts"
STAGER = REPO / "_kit/stage_rudroid_runtime.py"
spec = importlib.util.spec_from_file_location("stage_rudroid_runtime", STAGER)
stager = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stager)
@unittest.skipUnless((SCRIPTS / "test_linux_abi.py").is_file(), "Rudroid audit fixtures required")
class RuntimeSelectionTest(unittest.TestCase):
    def setUp(self):
        # Exercise the actual selection and audit tools using their shared ELF
        # fixture, including version tables and a real Release symbol export.
        sys.path.insert(0, str(SCRIPTS))
        try:
            from test_linux_abi import elf_bytes
        finally:
            sys.path.pop(0)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.elf_bytes = elf_bytes
        self.port = self.root / "port"
        self.port.mkdir()

    def test_media_manifest_and_staged_player(self):
        manifest = json.loads((REPO / "ports/hk/manifest.json").read_text())
        self.assertIs(manifest["rudroid_media"], True)
        script = self.root / "entry.sh"
        stager.stage_port_media({}, self.port, script)
        self.assertFalse((self.port / "media").exists())
        script.write_text('run_unity_game() {\n  launcher_compat_exec "$@" &\n}\n')
        kit = self.root / "media-kit"
        lock = self.root / "lock.json"
        with mock.patch.object(stager, "MEDIA_KIT", kit), mock.patch.object(stager, "MEDIA_LOCK", lock):
            with self.assertRaisesRegex(ValueError, "Missing portable"):
                stager.stage_port_media(manifest, self.port, script, RUDROID)
            (kit / "media").mkdir(parents=True)
            (kit / "relink").mkdir()
            for name in ("COPYING.LGPLv2.1", "LICENSE.md"):
                (kit / "relink" / name).write_text("license")
            blob = self.elf_bytes(rodata=b"media")
            names = {"plugin.so", "libmediandk.so", "decoder.so"}
            lock.write_text(json.dumps({n: hashlib.sha256(blob).hexdigest() for n in names}))
            for name in names:
                (kit / "media" / name).write_bytes(blob)
            stager.stage_port_media(manifest, self.port, script, RUDROID)
            self.assertEqual({p.name for p in (self.port / "media").iterdir()}, names)
            self.assertIn('unity_game_exec "$@" &', script.read_text())
            self.assertTrue((self.port / "licenses/FFmpeg-6.1.7-COPYING.LGPLv2.1").is_file())
            runtime = self.port / "runtime"
            elf = runtime / "rudroid.runtime/libandroid_elf_load.so"
            elf.parent.mkdir(parents=True)
            elf.write_bytes(blob)
            with self.assertRaisesRegex(ValueError, "Missing ARM64"):
                stager.stage_port_media(manifest, self.port, script, RUDROID, runtime)
            player = self.port / "gamedata/lib/arm64-v8a/libunity.so"
            player.parent.mkdir(parents=True)
            player.write_bytes(b"unknown")
            with self.assertRaises(subprocess.CalledProcessError):
                stager.stage_port_media(manifest, self.port, script, RUDROID, runtime)
            self.assertEqual(player.read_bytes(), b"unknown")
            self.assertFalse((runtime / "media").exists())
