# INPUT: launcher_platform.sh, child process environment and explicit runtime paths
# OUTPUT: optional Linux desktop, focus and ARM64 dynamic loader helpers
# POS: engine-independent helpers, no setup on source
launcher_linux_desktop() {
  local candidate
  LAUNCHER_HOST_RUNTIME=${XDG_RUNTIME_DIR:-}
  LAUNCHER_HOST_DISPLAY=
  LAUNCHER_HOST_SWAY=
  launcher_platform_find_wayland_socket || return 0
  LAUNCHER_HOST_DISPLAY=$LAUNCHER_PLATFORM_WAYLAND_DISPLAY
  LAUNCHER_HOST_RUNTIME=${LAUNCHER_PLATFORM_WAYLAND_DIR:-${LAUNCHER_PLATFORM_WAYLAND_SOCKET%/*}}
  if [ -S "${SWAYSOCK:-}" ]; then
    LAUNCHER_HOST_SWAY=$SWAYSOCK
    return 0
  fi
  for candidate in "$LAUNCHER_HOST_RUNTIME"/sway-ipc.*.sock; do
    [ -S "$candidate" ] || continue
    if [ -n "$LAUNCHER_HOST_SWAY" ]; then LAUNCHER_HOST_SWAY=; return 0; fi
    LAUNCHER_HOST_SWAY=$candidate
  done
  return 0
}

# PID is mandatory. Only accept simple literal titles, never Sway commands.
launcher_linux_focus() {
  local pid=$1 title=${2:-} criteria n=0
  case "$pid" in ''|0*|*[!0-9]*) return 0 ;; esac
  case "$title" in *[!a-zA-Z0-9_\ -]*) return 1 ;; esac
  [ -S "${LAUNCHER_HOST_SWAY:-}" ] && command -v swaymsg >/dev/null || return 0
  criteria="pid=$pid"
  if [ -n "$title" ]; then criteria="$criteria title=\"^$title$\""; fi
  while [ "$n" -lt 100 ]; do
    kill -0 "$pid" 2>/dev/null || return 0
    if swaymsg -s "$LAUNCHER_HOST_SWAY" -q "[$criteria] fullscreen enable, focus" 2>/dev/null; then return 0; fi
    n=$((n+1))
    sleep 0.25
  done
  echo "No matching Sway window for pid $pid" >&2
}

# Probe the exact executable and preload set. Keep the private libc paired
# with its loader. Optional trailing arguments replace system candidates in tests.
launcher_linux_loader() {
  local exe=$1 private=$2 paths=$3 preload=$4 candidate deps previous="" lib
  shift 4
  LAUNCHER_LOADER=
  LAUNCHER_LIBRARY_PATH=
  if [ "$#" = 0 ]; then
    set -- /lib/ld-linux-aarch64.so.1 /lib64/ld-linux-aarch64.so.1 /lib/aarch64-linux-gnu/ld-linux-aarch64.so.1
  fi
  if [ -n "$private" ]; then set -- "$@" "$private/ld-linux-aarch64.so.1"; fi
  for candidate in "$@"; do
    [ -x "$candidate" ] || continue
    if [ -n "$previous" ] && [ "$candidate" -ef "$previous" ]; then continue; fi
    previous=$candidate
    LAUNCHER_LIBRARY_PATH=$paths
    if [ "$candidate" = "$private/ld-linux-aarch64.so.1" ]; then
      LAUNCHER_LIBRARY_PATH="$private${paths:+:$paths}"
    fi
    set -- "$candidate" --library-path "$LAUNCHER_LIBRARY_PATH"
    if [ -n "$preload" ]; then set -- "$@" --preload "$preload"; fi
    if deps=$(LC_ALL=C "$@" --list "$exe" 2>&1); then
      case "$deps" in *'not found'*|*'cannot be preloaded'*) continue ;; esac
      local remaining=$preload
      while [ -n "$remaining" ]; do
        lib=${remaining%%:*}
        case "$deps" in *"${lib##*/}"*) ;; *) continue 2 ;; esac
        case "$remaining" in *:*) remaining=${remaining#*:} ;; *) break ;; esac
      done
      LAUNCHER_LOADER=$candidate
      return 0
    fi
  done
  LAUNCHER_LIBRARY_PATH=
  echo "No compatible ARM64 loader for $exe" >&2
  return 1
}
