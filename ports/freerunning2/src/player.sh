#!/bin/bash
# INPUT: PortMaster Weston 0.2 squashfs and local config.toml
# OUTPUT: isolated Unity Linux Player, virtual mouse and session log
# POS: Web Player session lifetime on ARM64 Linux
ulimit -c 0
D=$PWD
. ./session.sh
. ./launcher_platform.sh
. ./launcher_linux.sh
. ./launcher_weston.sh
launcher_linux_desktop

cleanup() {
  for job in "${focuspid:-}" "${padpid:-}" "${pid:-}"; do
    if [ -n "$job" ]; then kill "$job" 2>/dev/null; wait "$job" 2>/dev/null; fi
  done
  launcher_weston_stop
  if [ -n "$LEGACY_DIR" ]; then rmdir "$LEGACY_DIR/pulse" 2>/dev/null || true; fi
  legacy_cleanup
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
legacy_settings "$D/config.toml" || exit 1
export HOME=$D/home
launcher_weston_start "$1" "$LEGACY_DIR" "$width" "$height" fr2 || exit 1
L=$D/w/lib_aarch64
G=$L/graphics
legacy_loader || exit 1
# A live XOpenDisplay client starts lazy XWayland before Unity and keeps
# the session open. Bound the entire probe, including an unresponsive X server.
LEGACY_READY="$LEGACY_DIR/ready" ./legacy-pad >pad.log 2>&1 &
padpid=$!
launcher_weston_ready "$padpid" "$LEGACY_DIR/ready" || { tail -8 pad.log; exit 1; }
legacy_player_display
echo "Unity Web: X11=$DISPLAY Crusty mode=$CRUSTY_WLMODE output=$CRUSTY_WLDISP"
export CRUSTY_GL4ES=1 CRUSTY_LIBEGL=libEGL.so.1 CRUSTY_LIBSDL=libSDL2-2.0.so.0
export MALLOC_ARENA_MAX=2 BOX64_DYNAREC_BIGBLOCK=0 BOX64_LD_LIBRARY_PATH=$D/x64 BOX64_LOG=0
./legacy-pad --player "${player_loader[@]}" ./box64 ./Test.x86_64 -screen-fullscreen 1 -screen-width "$width" -screen-height "$height" -logFile /dev/stdout >player.log 2>&1 &
pid=$!
if [[ -S $LAUNCHER_HOST_SWAY ]]; then
  launcher_linux_focus "$pid" "Crusty SDL2 Backend" &
  focuspid=$!
fi
while kill -0 "$pid" 2>/dev/null && kill -0 "$padpid" 2>/dev/null; do
  if awk '/MemAvailable:/ {low=($2 < 105000)} END {exit !low}' /proc/meminfo; then
    echo "Low memory, stopping Player"
    exit 1
  fi
  sleep 1
done
if ! kill -0 "$pid" 2>/dev/null; then
  wait "$pid"; rc=$?; pid=
else
  wait "$padpid"; rc=$?; padpid=
fi
exit "$rc"
