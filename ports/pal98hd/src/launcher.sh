#!/bin/bash
# INPUT: Installed PortMaster, ARM64 native engine and local PAL98 data.
# OUTPUT: One SDL3 GLES or Vulkan session, restoring the display after exit.
# POS: Port-specific settings; platform ownership stays with Launcher Pack.
# PORTMASTER: pal98hd_jhaizhou, Je-仙剑98HD-jhaizhou.sh
[ -n "${BASH_VERSION:-}" ] || exec /bin/bash "$0" "$@"
#@KIT-BEGIN
KIT="$(cd "$(dirname "$0")/../../../_kit" && pwd)"
source "$KIT/portmaster_bootstrap.sh"
source "$KIT/launcher_platform.sh"
source "$KIT/launcher_compat.sh"
source "$KIT/portmaster_common.sh"
source "$KIT/launcher_artwork.sh"
#@KIT-END
PORT_NAME=pal98hd_jhaizhou
LOG_PREFIX='[PAL98HD]'
PAL_SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)" || exit 1
launcher_platform_es_handoff "$PAL_SCRIPT_DIR/${0##*/}" "$@" || exit 1
portmaster_init "$PAL_SCRIPT_DIR" || exit 1
GAMEDIR=
for base in "$PAL_SCRIPT_DIR" "/${directory#/}/ports"; do
    if [ -x "$base/pal98hd_jhaizhou/sdlpal-direct" ]; then GAMEDIR="$(cd "$base/pal98hd_jhaizhou" && pwd -P)"; break; fi
done
[ -n "$GAMEDIR" ] || { echo '未找到 pal98hd_jhaizhou/sdlpal-direct'; exit 1; }
cd "$GAMEDIR" || exit 1
exec 9>.hd-lock
flock -n 9 || exit 1
launcher_platform_start_log "$GAMEDIR/launcher.log" || exit 1
#@BUILD-LOG
game_pid=
finish_pal98() {
    status=$?
    trap - EXIT HUP INT TERM
    if [ -n "$game_pid" ]; then
        kill -TERM "$game_pid" 2>/dev/null || true
        wait "$game_pid" 2>/dev/null || true
    fi
    ( launcher_platform_finish )
    launcher_platform_finish_log "$status"
    exit "$status"
}
trap finish_pal98 EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
export PORTKIT_LAUNCHER_BIN_OVERRIDE="$GAMEDIR/bin/portkit-launcher"
portmaster_sync_launcher_artwork "$PAL_SCRIPT_DIR" "$0" "$PAL_SCRIPT_DIR"
launcher_platform_sdl_mappings "$GAMEDIR/gamecontroller-fallback.txt"
launcher_platform_es_acquire || exit 1
if ! launcher_platform_display && ! launcher_compat_sdl3_direct; then
    launcher_platform_acquire_display || exit 1
fi
# Probe the very same executable that will render the game. No archive or save is opened.
export PAL_PORT_DIR="$GAMEDIR"
export SDLPAL_HD_QUALITY="${SDLPAL_HD_QUALITY:-fast}"
backend="${PAL_RENDERER:-gles}"
engine="$GAMEDIR/sdlpal-direct"
export PAL_VULKAN_OK=0 PAL_GLES_OK=0
if launcher_compat_probe sdl3-vulkan vulkan "$GAMEDIR" PAL_RENDERER=vulkan \
        env PAL_RENDERER=vulkan "$engine" --probe-renderer; then
    PAL_VULKAN_OK=1
    vk_route=$LAUNCHER_COMPAT_PRESENTATION
else
    echo "[PAL98HD] Vulkan unavailable: $LAUNCHER_COMPAT_REASON"
fi
if launcher_compat_probe sdl3-gles gles "$GAMEDIR" PAL_RENDERER=gles \
        env PAL_RENDERER=gles "$engine" --probe-renderer; then
    PAL_GLES_OK=1
else
    echo "[PAL98HD] GLES unavailable: $LAUNCHER_COMPAT_REASON"
fi
echo "[PAL98HD] Vulkan=$PAL_VULKAN_OK GLES=$PAL_GLES_OK"
[ "$PAL_VULKAN_OK:$PAL_GLES_OK" != 0:0 ] || exit 1
if [ "${1:-}" = --display-check ]; then exit 0; fi
# Let the settings UI explain where to place the player's original package.
export PAL_DATA_FILE=
for archive in data/*.[pP][aA][lL]98[pP][aA][kK]; do
    [ -f "$archive" ] || continue
    if [ -n "$PAL_DATA_FILE" ]; then PAL_DATA_FILE=; break; fi
    PAL_DATA_FILE="$archive"
done
LAUNCH_ENV=
if [ -z "${SDLPAL_AUTO_SLOT:-}" ]; then
    # The outer owner alone restores the frontend on cancel or failure.
    LAUNCH_ENV="$GAMEDIR/love_ui/launch_config.env"
    (
        launcher_platform_finish() { :; }
        export LAUNCHER_UI_NATIVE_GAMEPAD=1
        run_love_launcher_ui "$GAMEDIR/love_ui"
        [ -n "$LAUNCH_ENV" ] || exit 43
        exit 42
    )
    case $? in
        0) exit 0 ;;
        42) ;;
        43) LAUNCH_ENV= ;;
        *) exit 1 ;;
    esac
fi
if [ -n "${LAUNCH_ENV:-}" ]; then
    set -e
    # Only read the settings we expose, never execute SD card contents.
    art= crt= fx=
    while IFS= read -r line; do
        case "$line" in
            "PAL_BACKEND='vulkan'") backend=vulkan ;;
            "PAL_BACKEND='gles'") backend=gles ;;
            "PAL_ART='0'") art=0 ;;
            "PAL_ART='1'") art=1 ;;
            "PAL_LIGHTING='full'") export SDLPAL_HD_QUALITY=full ;;
            "PAL_LIGHTING='fast'") export SDLPAL_HD_QUALITY=fast ;;
            "PAL_CRT='on'") crt=1 ;;
            "PAL_CRT='off'") crt=0 ;;
            "PAL_SWAP_AB='on'") export PAL_SWAP_AB=1 ;;
            "PAL_SWAP_AB='off'") export PAL_SWAP_AB=0 ;;
            "PAL_SWAP_XY='on'") export PAL_SWAP_XY=1 ;;
            "PAL_SWAP_XY='off'") export PAL_SWAP_XY=0 ;;
            "PAL_FX='2'") fx=2 ;;
            "PAL_FX='1'") fx=1 ;;
            "PAL_FX='0'") fx=0 ;;
        esac
    done < "$LAUNCH_ENV"
    [ -n "$art" ] && [ -n "$crt" ] && [ -n "$fx" ] || exit 1
    export SDLPAL_HD_VIEW="$art" SDLPAL_CRT="$crt" SDLPAL_FX="$fx"
    # Keep the next trip to the launcher in sync with the in-game menu.
    settings=data/direct-save/hd_settings.txt
    if [ -f "$settings" ]; then
        printf 'hd=%s\ncrt=%s\nfx=%s\n' "$art" "$crt" "$fx" > "$settings.tmp"
        mv "$settings.tmp" "$settings"
    fi
    set +e
fi
audio_setup
launcher_platform_prepare_game sdlpal-direct
run_pal() {
    export PAL_RENDERER="$1"
    launcher_compat_describe
    ( launcher_compat_exec "$GAMEDIR/run-engine" ) &
    game_pid=$!
    wait "$game_pid"
    result=$?
    game_pid=
}
# Only retry explicit device initialization failures. Never replay a failed session.
if [ "$PAL_VULKAN_OK" = 1 ] && { [ "$backend" = vulkan ] || [ "$PAL_GLES_OK" = 0 ]; }; then
    if launcher_compat_plan sdl3-vulkan vulkan "$GAMEDIR" "" "$vk_route"; then
        run_pal vulkan
        if [ "$result" != 78 ] || [ "$PAL_GLES_OK" != 1 ]; then exit "$result"; fi
        echo "[PAL98HD] Vulkan initialization failed, retrying GLES"
    fi
fi
[ "$PAL_GLES_OK" = 1 ] || exit 1
launcher_compat_plan sdl3-gles gles "$GAMEDIR" "" native || exit 1
run_pal gles
exit "$result"
