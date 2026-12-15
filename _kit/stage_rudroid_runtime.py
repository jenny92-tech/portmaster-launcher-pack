#!/usr/bin/env python3
# INPUT:  Launcher manifest and pinned portable Rudroid media kit
# OUTPUT: Media libraries, ABI and license receipts, prepared private Player
# POS:    Private port staging before publication of its archive
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from shutil import copyfile


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def run(script, *args):
    subprocess.run([sys.executable, script, *args], check=True)


def stage_media(scripts, staging, source, lock):
    # Media is an external NDK service, never an unchecked Rust kit member.
    names = {"plugin.so", "decoder.so", "libmediandk.so"}
    expected = json.loads(lock.read_text(encoding="utf-8"))
    if source.is_symlink() or not isinstance(expected, dict) or set(expected) != names:
        raise ValueError("Expected a locked, complete media plugin")
    dest = staging / "media"
    dest.mkdir()
    for name in sorted(names):
        member = source / name
        if member.is_symlink() or not member.is_file():
            raise ValueError(f"Invalid media input: {name}")
        copyfile(member, dest / name)
        if sha256(dest / name) != expected[name]:
            raise ValueError(f"Media digest mismatch: {name}")
    run(scripts / "linux_abi.py", "--dir", dest, "--max-glibc", "2.28",
        "--output", staging / "licenses/media-abi.json")
    write_json(staging / "licenses/media-sha256.json", expected)


ROOT = Path(__file__).resolve().parents[1]
MEDIA_KIT = ROOT / ".cache/rudroid-media/kit"
MEDIA_LOCK = Path(__file__).with_name("rudroid-media.sha256.json")


def stage_port_media(manifest, data, launcher, rudroid=None, runtime=None):
    """Launcher overlays contain no proprietary Player. Full exports must prepare it."""
    enabled = manifest.get("rudroid_media", False)
    if type(enabled) is not bool:
        raise ValueError("rudroid_media must be a boolean")
    if not enabled:
        return
    if manifest.get("runtime") != "Rudroid":
        raise ValueError("NDK media requires Rudroid")
    if rudroid is None:
        default = ROOT.parent / "rudroid"
        if not default.is_dir():
            default = ROOT.parent / "Rudroid"
        rudroid = Path(os.environ.get("RUDROID_SOURCE", default))
    kit = MEDIA_KIT
    source = launcher.read_text()
    # Older device exports have the pre-media handoff. Insert the same shared
    # function, never a second implementation or a process-wide LD_PRELOAD.
    call = '  unity_game_exec "$@" &'
    if call not in source:
        old = '  launcher_compat_exec "$@" &'
        anchor = "run_unity_game() {"
        if source.count(old) != 1 or source.count(anchor) != 1 or "unity_game_exec()" in source:
            raise ValueError("Cannot identify Unity media launch handoff")
        shared = (ROOT / "_kit/launcher_unity_common.sh").read_text()
        helper = shared[shared.index("unity_game_exec() {"):shared.index(anchor)]
        source = source.replace(anchor, helper + anchor).replace(old, call)
    if "unity_game_exec() {" not in source or "$ORIGIN/media/plugin.so" not in source:
        raise ValueError("Missing Unity media launch helper")

    dest = runtime or data
    player = data / "gamedata/lib/arm64-v8a/libunity.so"
    if runtime is not None and not (runtime / "rudroid.runtime/libandroid_elf_load.so").is_file():
        raise ValueError("NDK media requires android_elf_load")
    if not (kit / "media").is_dir():
        raise ValueError("Missing portable media kit. See _kit/README.md (rudroid_media)")
    with tempfile.TemporaryDirectory(dir=dest, prefix=".media-") as temp:
        stage_root = Path(temp)
        licenses = stage_root / "licenses"
        licenses.mkdir()
        stage_media(rudroid / "crates/scripts", stage_root, kit / "media", MEDIA_LOCK)
        for name in ("COPYING.LGPLv2.1", "LICENSE.md"):
            notice = kit / "relink" / name
            if notice.is_symlink() or not notice.is_file():
                raise ValueError("Missing FFmpeg notice: " + name)
            copyfile(notice, licenses / ("FFmpeg-6.1.7-" + name))
        if runtime is not None or (data / "gamedata").exists():
            if not player.is_file() or player.is_symlink():
                raise ValueError("Missing ARM64 Unity Player in media package")
            run(rudroid / "tools/unity_video.py", player, stage_root / "player")
        for folder in ("media", "licenses"):
            target = dest / folder
            if target.is_symlink() or (target.exists() and not target.is_dir()):
                raise ValueError("Unsafe media destination")
            target.mkdir(exist_ok=True)
            for item in (stage_root / folder).iterdir():
                item.replace(target / item.name)
        if (stage_root / "player").exists():
            (stage_root / "player").replace(player)
        if source != launcher.read_text():
            launcher.write_text(source)


def main():
    if sys.argv[1:2] == ["--port-media"]:
        parser = argparse.ArgumentParser(description="Stage manifest-selected NDK media")
        parser.add_argument("--port-media", type=Path, nargs=3, metavar=("MANIFEST", "DATA", "LAUNCHER"))
        manifest, data, launcher = parser.parse_args().port_media
        try:
            stage_port_media(json.loads(manifest.read_text()), data, launcher)
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            sys.exit(f"Cannot stage Rudroid media: {error}")
        return
    sys.exit("Expected --port-media MANIFEST DATA LAUNCHER")


if __name__ == "__main__":
    main()
