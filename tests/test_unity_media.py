from pathlib import Path
import subprocess
import tempfile
import unittest


MODULE = Path(__file__).resolve().parents[1] / "_kit/launcher_unity_common.sh"


class MediaLaunch(unittest.TestCase):
    def test_media_is_private_and_requires_complete_set(self):
        with tempfile.TemporaryDirectory(prefix="two words ") as root:
            media = Path(root, "media")
            media.mkdir()
            for name in ("plugin.so", "decoder.so", "libmediandk.so"):
                (media / name).write_bytes(b"test")
            def launch(program="unityloader", enabled=1):
                result = subprocess.run(["bash", "-c", """
                    source "$1"
                    UNITY_RUNTIME_DIR=$2
                    RUDROID_MEDIA=$4
                    LD_PRELOAD=previous
                    launcher_compat_exec() { printf '%s' "$LD_PRELOAD"; }
                    ( unity_game_exec "$2/$3" )
                    test "$LD_PRELOAD" = previous
                """, "test", str(MODULE), root, program, str(enabled)],
                    check=True, capture_output=True, text=True)
                return result.stdout
            self.assertEqual(launch(), "$ORIGIN/media/plugin.so:previous")
            self.assertEqual(launch(enabled=0), "previous")
            self.assertEqual(launch("helper"), "previous")
            (media / "decoder.so").write_bytes(b"")
            self.assertEqual(launch(), "previous")
