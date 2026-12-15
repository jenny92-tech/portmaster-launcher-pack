# INPUT: PortMaster Weston 0.2 ARM64 image, private runtime and game working directory
# OUTPUT: headless XWayland session for a dedicated child shell
# POS: optional X11 bridge, independent of native Wayland/Vulkan launch
# Only trust the Weston instance whose log we just truncated. Do not inherit
# a desktop DISPLAY, even if its X socket happens to be ready.
launcher_weston_display() {
    sed -n 's/.*xserver listening on display \(:[0-9][0-9]*\)[[:space:]]*$/\1/p' "$1" | tail -n 1
}

# Caller installs EXIT cleanup before start, keeps cwd and owns HOME.
launcher_weston_start() {
  local D=$PWD runtime=$2 width=$3 height=$4 socket=$5 n item L app_arch=aarch64
  LAUNCHER_WESTON_ROOT=$D
  LAUNCHER_WESTON_PATH=$PATH
  LAUNCHER_WESTON_LINKS=
  LAUNCHER_WESTON_MOUNTED=
  LAUNCHER_WESTON_PID=
  mkdir -p w || return 1
  mount -o loop,ro "$1" "$D/w" || return 1
  LAUNCHER_WESTON_MOUNTED=1
  for item in share fonts; do
    [ ! -e "/tmp/$item" ] && [ ! -L "/tmp/$item" ] || return 1
    ln -s "$D/w/$item" "/tmp/$item" || return 1
    LAUNCHER_WESTON_LINKS="$LAUNCHER_WESTON_LINKS $item"
  done
  L=$D/w/lib_aarch64
  export XDG_RUNTIME_DIR="$runtime"
  mkdir -p "$HOME" "$XDG_RUNTIME_DIR" /tmp/.X11-unix || return 1
  chmod 700 "$XDG_RUNTIME_DIR" || return 1
  export XKB_CONFIG_ROOT=$D/w/share/xkb PATH=$D/w/bin:$PATH
  export weston_dir=$D/w
  sed -n '146,156p' w/westonwrap.sh > "$XDG_RUNTIME_DIR/weston-env" || return 1
  . "$XDG_RUNTIME_DIR/weston-env" || return 1
  rm -f -- "$XDG_RUNTIME_DIR/weston-env"
  export XWAYLAND_LD_LIBRARY_PATH=$L/graphics/mesa_x11_stub
  cat > xw <<'END'
#!/bin/sh
cd "$weston_dir" || exit 1
exec ./bin/Xwayland -shm "$@"
END
  cat w/weston.ini > weston.ini || return 1
  printf '\n[xwayland]\npath=%s/xw\n' "$D" >> weston.ini || return 1
  unset DISPLAY WAYLAND_DISPLAY
  w/wp_weston -c "$D/weston.ini" -B headless --renderer=noop --width="$width" --height="$height" --shell=kiosk-shell.so -i0 -S"$socket" --xwayland >west.log 2>&1 &
  LAUNCHER_WESTON_PID=$!
  n=0
  while [ "$n" -lt 100 ]; do
    n=$((n+1))
    kill -0 "$LAUNCHER_WESTON_PID" 2>/dev/null || { tail -10 west.log; return 1; }
    DISPLAY=$(launcher_weston_display west.log)
    [ -n "$DISPLAY" ] && break
    sleep 0.1
  done
  [ -n "$DISPLAY" ] || { echo "Weston X11 display timed out"; return 1; }
  export DISPLAY WAYLAND_DISPLAY="$socket"
}

# The caller's X client signals only after a successful connection.
launcher_weston_ready() {
  local n=0
  while [ "$n" -lt 120 ]; do
    kill -0 "$1" 2>/dev/null || return 1
    [ ! -e "$2" ] || return 0
    n=$((n+1))
    sleep 0.1
  done
  echo "X11 connection timed out on $DISPLAY" >&2
  return 1
}

launcher_weston_stop() {
  [ -n "${LAUNCHER_WESTON_ROOT:-}" ] || return 0
  local D=$LAUNCHER_WESTON_ROOT item i
  if [ -n "$LAUNCHER_WESTON_PID" ]; then
    kill "$LAUNCHER_WESTON_PID" 2>/dev/null || true
    wait "$LAUNCHER_WESTON_PID" 2>/dev/null || true
  fi
  for item in $LAUNCHER_WESTON_LINKS; do
    if [ "$(readlink "/tmp/$item")" = "$D/w/$item" ]; then rm -f -- "/tmp/$item"; fi
  done
  # Weston helpers may still have the read-only runtime mapped at exit.
  if [ -n "$LAUNCHER_WESTON_MOUNTED" ]; then
    PATH="$LAUNCHER_WESTON_PATH"
    i=0
    while [ "$i" -lt 30 ]; do
      i=$((i+1))
      if umount "$D/w" 2>/dev/null; then i=0; break; fi
      sleep 0.1
    done
    if [ "$i" = 30 ]; then echo "Weston runtime remains mounted" >&2; fi
  fi
  LAUNCHER_WESTON_ROOT=
}
