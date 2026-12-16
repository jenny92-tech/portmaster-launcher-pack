# INPUT:  unittest、bash、端口 manifest 清单、临时 socket 与共享 launcher Shell 模块
# OUTPUT: 官方 PortMaster 引导、显示/尺寸回退、前端恢复与全部模板入口断言
# POS:    无真实设备副作用地验证统一平台启动边界
import pathlib
import socket
import subprocess
import tempfile
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]
PLATFORM = ROOT / '_kit/launcher_platform.sh'


class PlatformTests(unittest.TestCase):
    def test_button_dpad_fallback_respects_existing_guid(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / 'fallback'
            mapping = next(line for line in (ROOT / 'ports/appmanager/portable/share/gamecontrollerdb.txt').read_text().splitlines()
                           if ',rk3562-joystick,' in line)
            path.write_text(mapping + '\n')
            code = r"""
unset SDL_GAMECONTROLLERCONFIG_FILE SDL_GAMECONTROLLERCONFIG
controlfolder=$1
sdl_controllerconfig=$3
launcher_platform_sdl_mappings "$2"
printf '%s' "$SDL_GAMECONTROLLERCONFIG"
"""
            self.assertEqual(self.shell(code, tmp, path, ''), mapping)
            custom = mapping.split(',')[0] + ',custom,dpup:h0.1,'
            self.assertEqual(self.shell(code, tmp, path, custom), custom)
            (path.parent / 'gamecontrollerdb.txt').write_text(custom + '\n')
            self.assertEqual(self.shell(code, tmp, path, ''), '')

            partial = mapping.split(',')[0] + ',custom,a:b0,b:b1,back:b8,start:b9,dpup:b13,'
            expected = partial + 'dpdown:b14,dpleft:b15,dpright:b16,'
            (path.parent / 'gamecontrollerdb.txt').write_text(partial + '\n')
            self.assertEqual(self.shell(code, tmp, path, ''), expected)
            self.assertEqual(self.shell(code, tmp, path, partial), expected)
            self.assertEqual(self.shell(code, tmp, path, expected), expected)
            conflict = partial + 'guide:b16,'
            self.assertNotIn('dpright:b16', self.shell(code, tmp, path, conflict))
            self.assertEqual(self.shell(code, tmp, path, 'other,unrelated,a:b1,\n' + partial),
                             'other,unrelated,a:b1,\n' + expected)

    def test_es_detached_lease_releases_once_on_probe_failure_or_success(self):
        code = r"""
PORTKIT_ES_UNIT=portkit-es-42.service
grep() { [ "$verified" != no ]; }
launcher_platform_matches_compatible() { return 0; }
id() { echo 123; }
sudo() { [ "$3" = systemctl ] && [ "$4" = start ] && [ "$2" = -l ] && [ "$verified" != denied ]; }
systemctl() { [ "$1" = is-active ]; }
launcher_platform_es_control() { echo "$1"; }
verified=$1
( trap launcher_platform_release_display EXIT
  launcher_platform_es_acquire || exit 7
  launcher_compat_sdl3_direct || exit 8
  echo "$SDL_VIDEO_DRIVER"
  if [ "$2" = fail ]; then exit 9; fi
  launcher_platform_release_display
)
echo "$?"
"""
        self.assertEqual(self.shell(code,'no','fail'), '7')
        self.assertEqual(self.shell(code,'denied','fail'), '7')
        self.assertEqual(self.shell(code,'yes','fail'), 'stop\nkmsdrm\nstart\n9')
        self.assertEqual(self.shell(code,'yes','ok'), 'stop\nkmsdrm\nstart\n0')

    def test_es_handoff_only_without_compositor_and_only_on_matching_board(self):
        code = r"""
unset DISPLAY PORTKIT_ES_UNIT
launcher_platform_matches_compatible() { [ "$1" = "$board" ]; }
launcher_platform_find_wayland_socket() { [ "$live" = yes ]; }
systemctl() { [ "$active" = yes ]; }
systemd-run() { printf '%s\n' "$@"; }
id() { echo 123; }
sudo() { shift; "$@"; }
board=$1 live=$2 active=$3
launcher_platform_es_handoff "/ports/a b.sh" "one arg"
echo ordinary
"""
        for args in [('other','no','yes'), ('rockchip,rk3562','yes','yes'),
                     ('rockchip,rk3562','no','no')]:
            self.assertEqual(self.shell(code, *args), 'ordinary')
        result = self.shell(code, 'rockchip,rk3562','no','yes').splitlines()
        self.assertIn('--uid=123', result)
        self.assertIn('--wait', result)
        self.assertEqual(result[-3:], ['/bin/bash', '/ports/a b.sh', 'one arg'])

    def test_device_tree_match_requires_an_exact_complete_entry(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / 'compatible'
            path.write_bytes(b'allwinner,a523\0arm,sun55iw3p1\0')
            code = 'if launcher_platform_matches_compatible "$1" "$2"; then echo yes; else echo no; fi'
            self.assertEqual(self.shell(code, 'allwinner,a523', path), 'yes')
            self.assertEqual(self.shell(code, 'allwinner,a52', path), 'no')
            self.assertEqual(self.shell(code, 'allwinner,a523-pro', path), 'no')
            self.assertEqual(self.shell(code, 'allwinner,a523', path.with_name('missing')), 'no')

    def test_path_assignments_are_standalone_for_miniloong_fixer(self):
        source = (ROOT / '_kit/portmaster_bootstrap.sh').read_text()
        discovery = source.split('portmaster_discover() {', 1)[1].split('\n}', 1)[0]
        assignments = [line.strip() for line in discovery.splitlines()
                       if 'controlfolder=' in line]
        self.assertEqual(len(assignments), 4)
        for line in assignments:
            self.assertTrue(line.startswith('controlfolder='), line)

    def test_official_discovery_order(self):
        body = r'''
source "$1"
available="$2"
XDG_DATA_HOME=/fixture/data
[() {
  if builtin [ "$1" = -d ]; then
    case "$2" in
      /opt/system/Tools/PortMaster/) builtin [ "${available#a}" != "$available" ];;
      /opt/tools/PortMaster/) builtin [ "${available#*b}" != "$available" ];;
      /fixture/data/PortMaster/) builtin [ "${available#*c}" != "$available" ];;
      *) return 0;;
    esac
    return
  fi
  builtin [ "$@"
}
portmaster_discover /fixture/scripts
printf '%s' "$controlfolder"
'''
        for available, expected in (
            ('abc', '/opt/system/Tools/PortMaster'),
            ('bc', '/opt/tools/PortMaster'),
            ('c', '/fixture/data/PortMaster'),
            ('', '/roms/ports/PortMaster'),
        ):
            with self.subTest(available=available):
                self.assertEqual(self.shell(body, ROOT / '_kit/portmaster_bootstrap.sh',
                                            available), expected)

    def shell(self, body, *args):
        return subprocess.check_output(
            ['bash', '-c', 'source "${1%/*}/launcher_compat.sh"\nsource "$1"\nshift\n' + body,
             'platform-test', str(PLATFORM), *map(str, args)], text=True).strip()

    def test_live_socket_repairs_stale_runtime(self):
        self.assertEqual(self.shell(r'''
XDG_RUNTIME_DIR=/stale
WAYLAND_DISPLAY=wayland-0
SDL_VIDEODRIVER=kmsdrm
LIBGL_FB=4
[() {
  if builtin [ "$1" = -S ]; then
    builtin [ "$2" = /run/wayland-0 ]; return
  fi
  builtin [ "$@"
}
launcher_platform_display
printf '%s|%s|%s|%s' "$XDG_RUNTIME_DIR" "$WAYLAND_DISPLAY" "$SDL_VIDEODRIVER" "${LIBGL_FB:-}"
'''), '/run|wayland-0|wayland|')

    def test_absolute_socket(self):
        with tempfile.TemporaryDirectory(prefix='pk-') as tmp:
            endpoint = pathlib.Path(tmp) / 'wayland-test'
            with socket.socket(socket.AF_UNIX) as server:
                server.bind(str(endpoint))
                self.assertEqual(self.shell(r'''
WAYLAND_DISPLAY="$1"
launcher_platform_display
printf '%s|%s' "$WAYLAND_DISPLAY" "$SDL_VIDEODRIVER"
''', endpoint), str(endpoint) + '|wayland')

    def test_dead_wayland_and_native_backend(self):
        body = r'''
[() { if builtin [ "$1" = -S ]; then return 1; fi; builtin [ "$@"; }
SDL_VIDEODRIVER="$1"
WAYLAND_DISPLAY=/definitely-missing-wayland
launcher_platform_display || true
printf '%s|%s' "${SDL_VIDEODRIVER:-auto}" "${WAYLAND_DISPLAY:-none}"
'''
        self.assertEqual(self.shell(body, 'wayland'), 'auto|none')
        self.assertEqual(self.shell(body, 'mali'), 'mali|none')
        self.assertEqual(self.shell(body, 'kmsdrm'), 'kmsdrm|none')

    def test_resolution_respects_firmware_and_known_rotation(self):
        body = r'''
DISPLAY_WIDTH="$1"; DISPLAY_HEIGHT="$2"; CFW_NAME="$3"
SDL_VIDEODRIVER=wayland
cat() { printf '720,960'; }
launcher_platform_resolution
printf '%s|%s' "$DISPLAY_WIDTH" "$DISPLAY_HEIGHT"
'''
        self.assertEqual(self.shell(body, '1920', '1080', 'Loong'), '1920|1080')
        self.assertEqual(self.shell(body, '640', '480', 'Loong'), '960|720')
        self.assertEqual(self.shell(body, '640', '480', 'Other'), '640|480')
        self.assertEqual(self.shell(body, '', '', 'Loong'), '960|720')
        self.assertEqual(self.shell(body, '', '', 'Other'), '720|960')
        self.assertEqual(self.shell(r'''
unset DISPLAY_WIDTH DISPLAY_HEIGHT
cat() { printf 'bad'; }
launcher_platform_resolution 1280 720
printf '%s|%s' "$DISPLAY_WIDTH" "$DISPLAY_HEIGHT"
'''), '1280|720')

    def test_stock_control_api_is_sufficient(self):
        with tempfile.TemporaryDirectory(prefix='pk-') as tmp:
            control = pathlib.Path(tmp)
            (control / 'control.txt').write_text(
                'CFW_NAME=Stock\nDISPLAY_WIDTH=960\nDISPLAY_HEIGHT=720\n'
                'get_controls() { sdl_controllerconfig=stock-map; }\n'
                'pm_platform_helper() { :; }\npm_finish() { :; }\nfalse\n')
            result = self.shell(r'''
source "$1"
fixture="$2"
portmaster_discover() { controlfolder="$fixture"; }
launcher_platform_display() { return 1; }
portmaster_init /unused
printf '%s|%s|%s' "$CFW_NAME" "$sdl_controllerconfig" "$DISPLAY_WIDTH"
''', ROOT / '_kit/portmaster_bootstrap.sh', control)
            self.assertEqual(result, 'Stock|stock-map|960')

    def test_ui_backend_is_not_inherited_by_game(self):
        with tempfile.TemporaryDirectory(prefix='pk-') as tmp:
            fixture = pathlib.Path(tmp)
            (fixture / 'main.lua').write_text('-- fixture\n')
            runtime = fixture / 'runtime.txt'
            runtime.write_text('LOVE_GPTK=fake\nLOVE_RUN=fake_love\nGPTOKEYB=true\n')
            result = self.shell(r'''
source "$1"
GAMEDIR="$2"; controlfolder="$2"; runtime="$3"
PORT_NAME=test; LOG_PREFIX=test
SDL_VIDEODRIVER=kmsdrm
LIBGL_FB=parent
XDG_RUNTIME_DIR=/unused
portkit_launcher() { printf '%s\n' "$runtime"; }
_love_provide_font() { :; }
launcher_platform_display() { return 1; }
pm_platform_helper() { :; }
fake_love() { printf "NEW='settings'\n" > "$1/launch_config.env"; printf 'ui=%s\n' "${SDL_VIDEODRIVER:-auto}"; return 42; }
run_love_launcher_ui "$GAMEDIR"
printf 'game=%s|%s|%s\n' "$SDL_VIDEODRIVER" "$LIBGL_FB" "$launcher_exit"
''', ROOT / '_kit/portmaster_common.sh', fixture, runtime)
            self.assertIn('ui=auto', result)
            self.assertIn('game=kmsdrm|parent|42', result)

    def test_unavailable_ui_does_not_return_a_stale_environment(self):
        with tempfile.TemporaryDirectory(prefix='pk-') as tmp:
            fixture = pathlib.Path(tmp)
            stale = fixture / 'launch_config.env'
            stale.write_text("STALE='do not source'\n")
            result = self.shell(r'''
source "$1"
GAMEDIR="$2"; controlfolder="$2"; LOG_PREFIX=test
portkit_launcher() { :; }
run_love_launcher_ui "$GAMEDIR"
printf 'env=<%s>\n' "$LAUNCH_ENV"
''', ROOT / '_kit/portmaster_common.sh', fixture)
            self.assertIn('env=<>', result)
            self.assertEqual(stale.read_text(), "STALE='do not source'\n")

    def test_failed_ui_or_missing_saved_environment_prevents_game_handoff(self):
        for code, save in ((17, False), (42, False), (42, True), (0, False)):
            with self.subTest(code=code, save=save), tempfile.TemporaryDirectory(prefix='pk-') as tmp:
                fixture = pathlib.Path(tmp)
                (fixture / 'main.lua').write_text('-- fixture\n')
                (fixture / 'launch_config.env').write_text("OLD='stale'\n")
                runtime = fixture / 'runtime.txt'
                runtime.write_text('LOVE_GPTK=fake\nLOVE_RUN=fake_love\nGPTOKEYB=true\n')
                body = r'''
source "$1"
GAMEDIR="$2"; controlfolder="$2"; runtime="$3"; code="$4"; save="$5"
LOG_PREFIX=test
portkit_launcher() { printf '%s\n' "$runtime"; }
_love_provide_font() { :; }
launcher_platform_display() { return 1; }
launcher_platform_finish() { echo FINISHED; }
pm_platform_helper() { :; }
fake_love() {
  if [ "$save" = yes ]; then printf "NEW='complete'\n" > "$1/launch_config.env"; fi
  return "$code"
}
cd /
run_love_launcher_ui "$GAMEDIR"
printf 'HANDOFF=%s\n' "$LAUNCH_ENV"
'''
                result = subprocess.run(
                    ['bash', '-c', 'source "${1%/*}/launcher_compat.sh"\nsource "$1"\nshift\n' + body, 'ui-test', str(PLATFORM),
                     str(ROOT / '_kit/portmaster_common.sh'), str(fixture), str(runtime),
                     str(code), 'yes' if save else 'no'], text=True, capture_output=True)
                if code == 42 and save:
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertIn('HANDOFF=' + str(fixture.resolve() / 'launch_config.env'), result.stdout)
                else:
                    self.assertNotIn('HANDOFF=', result.stdout)
                    self.assertIn('FINISHED', result.stdout)
                    self.assertEqual(result.returncode, 0 if code == 0 else 1, result.stderr)

    def test_rudroid_private_cpp_runtime_is_optional_and_legacy_bundle_is_checked(self):
        with tempfile.TemporaryDirectory(prefix='pk-') as tmp:
            fixture = pathlib.Path(tmp)
            runtime = fixture / 'rudroid.runtime'
            runtime.mkdir()
            body = r'''
source "$1"
GAMEDIR="$2"; LOG_PREFIX=test; LD_LIBRARY_PATH=/existing
prepare_unityloader_private_libs
'''
            self.shell(body, ROOT / '_kit/launcher_unity_common.sh', fixture)
            runtime.rmdir()
            with self.assertRaises(subprocess.CalledProcessError):
                self.shell(body, ROOT / '_kit/launcher_unity_common.sh', fixture)
            private = fixture / 'unityloader.libs'
            private.mkdir()
            (private / 'libstdc++.so.6').touch()
            (private / 'libgcc_s.so.1').touch()
            result = self.shell(body + '\nprintf "%s" "$LD_LIBRARY_PATH"',
                                ROOT / '_kit/launcher_unity_common.sh', fixture)
            self.assertEqual(result, str(private) + ':/existing')

    def test_separate_unity_runtime_keeps_game_paths_and_routes_executables(self):
        with tempfile.TemporaryDirectory(prefix='pk-') as tmp:
            base = pathlib.Path(tmp)
            game = base / 'game data'
            runtime = base / 'executable runtime'
            game.mkdir()
            (runtime / 'rudroid.runtime').mkdir(parents=True)
            (runtime / 'bin').mkdir()
            for relative in ('unityloader', 'gptokeyb', 'bin/portkit-launcher'):
                path = runtime / relative
                path.write_text('#!/bin/sh\nexit 0\n')
                path.chmod(0o755)
            result = self.shell(r'''
source "$1"
GAMEDIR="$2"; UNITY_RUNTIME_DIR="$3"; LOG_PREFIX=test
resolve_unity_runtime || exit 1
prepare_unityloader_private_libs || exit 1
printf '%s|%s|%s|%s' "$GAMEDIR" "$UNITY_RUNTIME_DIR" "$PORTKIT_LAUNCHER_BIN_OVERRIDE" "$GPTOKEYB"
''', ROOT / '_kit/launcher_unity_common.sh', game, runtime)
            self.assertEqual(result, '|'.join(map(str, [game, runtime, runtime / 'bin/portkit-launcher', runtime / 'gptokeyb'])))
            (runtime / 'unityloader').unlink()
            with self.assertRaises(subprocess.CalledProcessError):
                self.shell(r'''
source "$1"
GAMEDIR="$2"; UNITY_RUNTIME_DIR="$3"; LOG_PREFIX=test
resolve_unity_runtime || exit 1
''', ROOT / '_kit/launcher_unity_common.sh', game, runtime)

    def test_cached_love_runs_with_its_libraries_only_inside_ui_process(self):
        with tempfile.TemporaryDirectory(prefix='pk-') as tmp:
            fixture = pathlib.Path(tmp)
            (fixture / 'main.lua').write_text('-- fixture\n')
            runtime = fixture / 'executable runtime'
            (runtime / 'love/libs.aarch64').mkdir(parents=True)
            executable = runtime / 'love/love.aarch64'
            executable.write_text('#!/bin/sh\nprintf "NEW=settings\\n" > "$1/launch_config.env"\nprintf "UI_LIBS=%s\\n" "$LD_LIBRARY_PATH"\nexit 42\n')
            executable.chmod(0o755)
            runtime_txt = fixture / 'love.txt'
            runtime_txt.write_text('LOVE_GPTK=love.aarch64\nLOVE_RUN=wrong_love\nGPTOKEYB=true\n')
            result = self.shell(r'''
source "$1"
GAMEDIR="$2"; controlfolder="$2"; runtime_txt="$3"; UNITY_RUNTIME_DIR="$4"
LOG_PREFIX=test; LD_LIBRARY_PATH=/parent
portkit_launcher() { printf '%s\n' "$runtime_txt"; }
_love_provide_font() { :; }
launcher_platform_display() { return 1; }
pm_platform_helper() { :; }
wrong_love() { echo WRONG_RUNTIME; return 17; }
run_love_launcher_ui "$GAMEDIR"
printf 'GAME_LIBS=%s\n' "$LD_LIBRARY_PATH"
''', ROOT / '_kit/portmaster_common.sh', fixture, runtime_txt, runtime)
            self.assertIn('UI_LIBS=' + str(runtime / 'love/libs.aarch64') + ':/parent', result)
            self.assertIn('GAME_LIBS=/parent', result)
            self.assertNotIn('WRONG_RUNTIME', result)

    def test_legacy_exec_identity_is_centralized(self):
        body = r'''
CFW_NAME="$1"
exec() { printf '%s|' "$@"; }
launcher_platform_exec ./godot.mono --main-pack 'a game.pck'
'''
        self.assertEqual(self.shell(body, 'Loong'),
                         '-a|unityloader|./godot.mono|--main-pack|a game.pck|')
        self.assertEqual(self.shell(body, 'Stock'),
                         './godot.mono|--main-pack|a game.pck|')

    def test_frontend_cleanup_only_resumes_owned_runner(self):
        result = self.shell(r'''
launcher_platform_display() { return 1; }
CFW_NAME=TrimUI
launcher_platform_matches_compatible() { [ "$1" = allwinner,a523 ]; }
pidof() { case "$1" in MainUI) echo 101;; runtrimui.sh) echo 202;; esac; }
kill() { printf '%s %s\n' "$1" "$2"; }
sleep() { :; }
launcher_platform_acquire_display
launcher_platform_release_display
launcher_platform_release_display
''')
        self.assertEqual(result.splitlines(), ['-STOP 202', '-KILL 101', '-CONT 202'])

    def test_recovery_adapter_requires_matching_firmware_and_hardware(self):
        for firmware, board, supported in [('TrimUI', 'allwinner,a523', True),
                                            ('unknown', 'allwinner,a523', False),
                                            ('TrimUI', 'other-board', False)]:
            with self.subTest(firmware=firmware, board=board):
                result = self.shell(r'''
CFW_NAME="$1"; BOARD="$2"
launcher_platform_matches_compatible() { [ "$1" = "$BOARD" ]; }
launcher_platform_display() { return 1; }
pidof() { echo 'unexpected process lookup' >&2; return 1; }
if launcher_platform_can_acquire_display; then echo supported
else launcher_platform_acquire_display && exit 99; echo unsupported; fi
''', firmware, board)
                self.assertEqual(result, 'supported' if supported else 'unsupported')

    def test_frontend_restart_gap_still_holds_runner_until_release(self):
        result = self.shell(r'''
CFW_NAME=TrimUI
launcher_platform_display() { return 1; }
launcher_platform_matches_compatible() { return 0; }
pidof() { case "$1" in MainUI) return 1;; runtrimui.sh) echo 202;; esac; }
kill() { printf '%s %s\n' "$1" "$2"; }
sleep() { :; }
launcher_platform_acquire_display || exit 99
launcher_platform_release_display
''')
        self.assertEqual(result.splitlines(), ['-STOP 202', '-CONT 202'])

    def test_compositor_never_stops_frontend(self):
        self.assertEqual(self.shell(r'''
launcher_platform_display() { return 0; }
pidof() { echo unexpected; }
kill() { echo unexpected; }
launcher_platform_acquire_display
launcher_platform_release_display
'''), '')

    def test_all_ordinary_launchers_use_shared_platform(self):
        templates = sorted((ROOT / 'ports').glob('*/love/launcher.sh.template'))
        templates.extend(ROOT / 'ports' / port / 'src/launcher.sh'
                         for port in ('batomon', 'pal98hd', 'emberward', 'soulknight_ns'))
        declared_ports = {manifest.parent.name for manifest in
                          (ROOT / 'ports').glob('*/manifest.json')}
        self.assertEqual({template.parent.parent.name for template in templates},
                         declared_ports - {
                             'appmanager', 'wine-loongos', 'd2r_ns_2g', 'pvz_portable_jenny'
                         })
        for template in templates:
            with self.subTest(template=template):
                content = template.read_text()
                self.assertIn('source "$KIT/launcher_platform.sh"', content)
                self.assertIn('portmaster_init "', content)
                code = '\n'.join(line for line in content.splitlines()
                                 if not line.lstrip().startswith('#'))
                for obsolete in ('"Loong"', '/run/wayland-0', 'restore_unity_handheld_input',
                                 'exec -a unityloader', 'killall -KILL MainUI'):
                    self.assertNotIn(obsolete, code)


if __name__ == '__main__':
    unittest.main()
