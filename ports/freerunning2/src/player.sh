#!/bin/bash
# INPUT: PortMaster Weston 0.2 squashfs and local config.toml
# OUTPUT: isolated Unity Linux Player, virtual mouse and session log
# POS: Web Player session lifetime on TrimUI
ulimit -c 0
D=$PWD
export PYTHONDONTWRITEBYTECODE=1
. ./session.sh


original_path=$PATH
links=
mounted=
cleanup() {
  for job in "${padpid:-}" "${pid:-}" "${wp:-}"; do
    if [ -n "$job" ]; then kill "$job" 2>/dev/null; wait "$job" 2>/dev/null; fi
  done
  for item in $links; do
    if [ "$(readlink "/tmp/$item")" = "$D/w/$item" ]; then unlink "/tmp/$item"; fi
  done
  # Weston helpers may still have the read-only runtime mapped at exit.
  if [ -n "$mounted" ]; then
    PATH="$original_path"
    for ((i=0; i<30; i++)); do
      umount "$D/w" 2>/dev/null && break
      sleep 0.1
    done
    if [ "$i" = 30 ]; then echo "Weston runtime remains mounted" >&2; fi
  fi
  if [ -n "$LEGACY_DIR" ]; then rmdir "$LEGACY_DIR/pulse" 2>/dev/null || true; fi
  legacy_cleanup
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
legacy_settings "$D/config.toml" || exit 1
legacy_watch
mkdir -p w
mount -o loop,ro "$1" "$D/w" || exit 1
mounted=1
for item in share fonts; do
  [ ! -e "/tmp/$item" ] && [ ! -L "/tmp/$item" ] || exit 1
  ln -s "$D/w/$item" "/tmp/$item" || exit 1
  links="$links $item"
done
L=$D/w/lib_aarch64
export HOME=$D/home XDG_RUNTIME_DIR="$LEGACY_DIR"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" /tmp/.X11-unix
chmod 700 "$XDG_RUNTIME_DIR"
export XKB_CONFIG_ROOT=$D/w/share/xkb PATH=$D/w/bin:$PATH
export weston_dir=$D/w
source <(sed -n '146,156p' w/westonwrap.sh)
export XWAYLAND_LD_LIBRARY_PATH=$L/graphics/mesa_x11_stub
cat > xw <<'END'
#!/bin/sh
cd "$weston_dir" || exit 1
exec ./bin/Xwayland -shm "$@"
END
cat w/weston.ini > weston.ini
printf '\n[xwayland]\npath=%s/xw\n' "$D" >> weston.ini
w/wp_weston -c "$D/weston.ini" -B headless --renderer=noop --width="$width" --height="$height" --shell=kiosk-shell.so -i0 -Sfr2 --xwayland >west.log 2>&1 &
wp=$!
sleep 1
tail -6 west.log
kill -0 $wp || exit 1
export DISPLAY=:0 WAYLAND_DISPLAY=fr2 CRUSTY_WLDISP=fr2 CRUSTY_WLMODE=0 CRUSTY_GL4ES=1 CRUSTY_LIBEGL=/usr/lib/libEGL.so.1 CRUSTY_LIBSDL=/usr/lib/libSDL2-2.0.so.0 XDG_SESSION_TYPE=x11
G=$L/graphics
export MALLOC_ARENA_MAX=2 BOX64_DYNAREC_BIGBLOCK=0 BOX64_LD_LIBRARY_PATH=$D/x64 BOX64_LOG=0
./legacy-pad --player ./glibc/ld-linux-aarch64.so.1 --library-path "$D/glibc:$G/gl4es_glxpass:$G/crusty_glx:$L" --preload "$D/legacy-present.so:$G/crusty_glx/libcrusty.so" ./box64 ./Test.x86_64 -screen-fullscreen 1 -screen-width "$width" -screen-height "$height" -logFile /dev/stdout >player.log 2>&1 &
pid=$!
# XWayland is created lazily by the Player.
for ((n=0; n<200; n++)); do
  kill -0 "$pid" || exit 1
  [ -S /tmp/.X11-unix/X0 ] && break
  sleep 0.1
done
sleep 1
./legacy-pad >pad.log 2>&1 &
padpid=$!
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
