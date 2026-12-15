#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
source _kit/launcher_platform.sh
source _kit/launcher_linux.sh
source _kit/launcher_weston.sh
tmp=$(mktemp -d)
trap 'rm -f -- "$tmp/log" "$tmp/wayland-12" "$tmp/wayland-9" "$tmp/sway-ipc.test.sock" "$tmp/focus"; rmdir "$tmp"' EXIT
for index in 0 1 12; do
    printf '[test] xserver listening on display :%s\n' "$index" > "$tmp/log"
    [[ $(launcher_weston_display "$tmp/log") == ":$index" ]]
done
echo 'xserver listening on display :1bad' > "$tmp/log"
[[ -z $(launcher_weston_display "$tmp/log") ]]
export XDG_RUNTIME_DIR=$tmp WAYLAND_DISPLAY=wayland-12 SDL_VIDEODRIVER=wayland
unset SWAYSOCK
launcher_linux_desktop
[[ -z $LAUNCHER_HOST_DISPLAY ]]
python3 - "$tmp" <<'PY'
import socket, sys
for name in ('wayland-12', 'sway-ipc.test.sock'):
    with socket.socket(socket.AF_UNIX) as sock:
        sock.bind(sys.argv[1] + '/' + name)
PY
unset WAYLAND_DISPLAY
launcher_linux_desktop
[[ $LAUNCHER_HOST_DISPLAY == wayland-12 && $LAUNCHER_HOST_RUNTIME == "$tmp" ]]
launcher_weston_ready "$$" "$tmp/log"
swaymsg() { printf '%s\n' "$*" > "$tmp/focus"; }
launcher_linux_focus "$$" "Crusty SDL2 Backend"
grep -Fq "[pid=$$ title=\"^Crusty SDL2 Backend$\"] fullscreen enable, focus" "$tmp/focus"
launcher_linux_focus invalid
D=$tmp
L=$tmp/lib
G=$L/graphics
mkdir "$D/glibc"
cat > "$D/loader" <<'SH'
#!/bin/sh
echo "client.so backend.so"
case "$0" in
  */glibc/*) exit 0 ;;
  *) [ -z "$REJECT" ] || echo "GLIBC_2.35 not found" ;;
esac
SH
chmod +x "$D/loader"
cp "$D/loader" "$D/glibc/ld-linux-aarch64.so.1"
launcher_linux_loader "$D/game" "$D/glibc" "$L" "client.so:backend.so" "$D/loader"
[[ $LAUNCHER_LOADER == "$D/loader" && $LAUNCHER_LIBRARY_PATH != *glibc* ]]
REJECT=yes launcher_linux_loader "$D/game" "$D/glibc" "$L" "client.so:backend.so" "$D/loader"
[[ $LAUNCHER_LOADER == "$D/glibc/ld-linux-aarch64.so.1" && $LAUNCHER_LIBRARY_PATH == "$D/glibc:"* ]]
rm -f -- "$D/loader" "$D/glibc/ld-linux-aarch64.so.1"
rmdir "$D/glibc"
python3 - "$tmp/wayland-9" <<'END'
import socket, sys
with socket.socket(socket.AF_UNIX) as sock:
    sock.bind(sys.argv[1])
END
launcher_linux_desktop
[[ -z $LAUNCHER_HOST_DISPLAY ]]
WAYLAND_DISPLAY=wayland-9 launcher_linux_desktop
[[ $LAUNCHER_HOST_DISPLAY == wayland-9 ]]
if launcher_linux_loader "$D/game" "" "$L" "" "$D/missing" 2>/dev/null; then exit 1; fi
[[ -z $LAUNCHER_LOADER && -z $LAUNCHER_LIBRARY_PATH ]]
echo 'session tests passed'
