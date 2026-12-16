#!/bin/sh
# Exercise the launch handoff in a temporary port with no display or mounts.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
{
  sed '/^#@KIT-BEGIN/,$d' src/launcher.sh
  cat <<'MOCK'
portmaster_discover() { controlfolder="$1/PortMaster"; }
portmaster_init() { portmaster_discover "$1"; unset SCRIPT_DIR; directory=unused; }
flock() { :; }
launcher_platform_es_handoff() { :; }
launcher_platform_es_acquire() { :; }
launcher_platform_sdl_mappings() { :; }
launcher_platform_start_log() { :; }
launcher_platform_finish_log() { :; }
launcher_platform_finish() { :; }
portmaster_sync_launcher_artwork() { :; }
launcher_platform_display() { return 0; }
launcher_compat_probe() {
    LAUNCHER_COMPAT_PRESENTATION=native
    case "$2" in vulkan) [ "${NO_VK:-0}" = 0 ] || return 1 ;; esac
    shift 4
    "$@"
}
launcher_compat_plan() { return 0; }
launcher_compat_describe() { :; }
audio_setup() { :; }
launcher_platform_prepare_game() { :; }
launcher_compat_exec() { exec "$@"; }
run_love_launcher_ui() { (cd "$1" && "$controlfolder/runtimes/love_11.5/love.aarch64"); }
MOCK
  sed '1,/^#@KIT-END/d' src/launcher.sh
} > "$tmp/Je-仙剑98HD-jhaizhou.sh"
cd "$tmp"
mkdir -p pal98hd_jhaizhou/data pal98hd_jhaizhou/love_ui PortMaster/runtimes/love_11.5
touch "pal98hd_jhaizhou/data/原包.PAL98PAK" pal98hd_jhaizhou/love_ui/main.lua
cat >PortMaster/runtimes/love_11.5/love.aarch64 <<'UI'
#!/bin/sh
cat >launch_config.env <<'SETTINGS'
PAL_BACKEND='vulkan'
PAL_ART='0'
PAL_CRT='on'
PAL_FX='2'
PAL_LIGHTING='full'
PAL_SWAP_AB='off'
PAL_SWAP_XY='on'
SETTINGS
exit 42
UI
cat >pal98hd_jhaizhou/sdlpal-direct <<'GAME'
#!/bin/sh
set -eu
if [ "${1:-}" = --probe-renderer ]; then exit 0; fi
[ "$PAL_PORT_DIR" = "$PWD" ]
[ "$PAL_SWAP_AB:$PAL_SWAP_XY" = "0:1" ]
[ "$SDLPAL_HD_VIEW:$SDLPAL_CRT:$SDLPAL_FX:$SDLPAL_HD_QUALITY" = "0:1:2:full" ]
[ "$PAL_DATA_FILE" = "data/原包.PAL98PAK" ]
echo "$PAL_RENDERER" >> calls
if [ "$PAL_RENDERER" = vulkan ]; then exit "${VK_STATUS:-0}"; fi
GAME
chmod +x pal98hd_jhaizhou/sdlpal-direct PortMaster/runtimes/love_11.5/love.aarch64
ln -s sdlpal-direct pal98hd_jhaizhou/run-engine
NO_VK=1 bash ./Je-仙剑98HD-jhaizhou.sh
bash ./Je-仙剑98HD-jhaizhou.sh
VK_STATUS=78 bash ./Je-仙剑98HD-jhaizhou.sh
VK_STATUS=5 bash ./Je-仙剑98HD-jhaizhou.sh && exit 1 || test "$?" = 5
[ "$(cat pal98hd_jhaizhou/calls)" = "$(printf 'gles\nvulkan\nvulkan\ngles\nvulkan')" ]
echo "Je renderer selection, settings and fallback OK"
