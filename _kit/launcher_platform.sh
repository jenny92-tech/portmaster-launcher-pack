#!/bin/bash
# INPUT:  系统显示环境、device-tree、Wayland、PortMaster hooks、输入服务与 awk/FIFO 有界日志工具
# OUTPUT: launcher_platform_* 显示/尺寸、异常日志、游戏生命周期与旧固件兼容入口
# POS:    随启动包内联的系统适配层，不依赖定制 PortMaster 版本

# Keep third-party UI startup output off the card in normal sessions. Only
# failures, structured runtime errors or explicit diagnostics retain context.
launcher_platform_start_log() {
  LAUNCHER_LOG_TARGET="$1"
  if [ "${RUDROID_DIAGNOSTICS:-0}" = 1 ] || [ "${BOGODROID_DIAGNOSTICS:-0}" = 1 ]; then
    exec > "$LAUNCHER_LOG_TARGET" 2>&1
    return 0
  fi
  LAUNCHER_LOG_DIR=$(mktemp -d "${TMPDIR:-/tmp}/portkit-log.XXXXXX") || return 1
  mkfifo "$LAUNCHER_LOG_DIR/stream" || { rmdir "$LAUNCHER_LOG_DIR"; return 1; }
  LAUNCHER_LOG_END="__PORTKIT_END_${LAUNCHER_LOG_DIR##*/}__:"
  LC_ALL=C awk -v output="$LAUNCHER_LOG_TARGET" -v kept="$LAUNCHER_LOG_DIR/retained" \
    -v end_marker="$LAUNCHER_LOG_END" '
    BEGIN { status=1 }
    substr($0,1,length(end_marker))==end_marker {
      value=substr($0,length(end_marker)+1)
      if (value ~ /^[0-9]+$/) { status=value+0; exit }
    }
    {
      if (NR==1) header=substr($0,1,511) "\n"
      if ($0 ~ /^\[(ERROR|FATAL)\]/ && !failure) { failure=1; first_error=substr($0,1,4095) "\n" }
      buffer=buffer $0 "\n"
      if (length(buffer)>60300) buffer=substr(buffer,length(buffer)-60300+1)
    }
    END {
      if (status || failure) {
        printf "%s%s%s",header,first_error,buffer > output
        print "1" > kept
      } else printf "%s","" > output
      close(output)
    }
  ' "$LAUNCHER_LOG_DIR/stream" &
  LAUNCHER_LOG_PID=$!
  exec > "$LAUNCHER_LOG_DIR/stream" 2>&1
  trap 'launcher_platform_finish_log "$?"' EXIT
}

launcher_platform_log_needed() {
  [ "${1:-0}" != 0 ] || [ "${LAUNCHER_LOG_RETAINED:-0}" = 1 ] ||
    [ "${RUDROID_DIAGNOSTICS:-0}" = 1 ] || [ "${BOGODROID_DIAGNOSTICS:-0}" = 1 ]
}

launcher_platform_finish_log() {
  [ -n "${LAUNCHER_LOG_DIR:-}" ] || return 0
  printf '\n%s%s\n' "$LAUNCHER_LOG_END" "${1:-0}"
  exec > /dev/null 2>&1
  LAUNCHER_LOG_RETAINED=0
  wait "$LAUNCHER_LOG_PID" || LAUNCHER_LOG_RETAINED=1
  [ ! -f "$LAUNCHER_LOG_DIR/retained" ] || LAUNCHER_LOG_RETAINED=1
  rm -f -- "$LAUNCHER_LOG_DIR/stream" "$LAUNCHER_LOG_DIR/retained"
  rmdir "$LAUNCHER_LOG_DIR"
  unset LAUNCHER_LOG_DIR LAUNCHER_LOG_PID
}

# Locate a live Wayland socket without mutating the caller's environment.
launcher_platform_find_wayland_socket() {
  local display="${WAYLAND_DISPLAY:-wayland-0}" dir candidate
  LAUNCHER_PLATFORM_WAYLAND_DIR=""
  LAUNCHER_PLATFORM_WAYLAND_DISPLAY=""
  LAUNCHER_PLATFORM_WAYLAND_SOCKET=""
  case "$display" in
    /*)
      if [ -S "$display" ]; then
        LAUNCHER_PLATFORM_WAYLAND_DISPLAY="$display"
        LAUNCHER_PLATFORM_WAYLAND_SOCKET="$display"
        return 0
      fi
      display=wayland-0
      ;;
  esac
  local uid
  uid=$(id -u)
  for dir in "${XDG_RUNTIME_DIR:-}" /run "/run/user/$uid" "/run/${uid}-runtime-dir" /var/run "/var/run/${uid}-runtime-dir"; do
    [ -n "$dir" ] || continue
    for candidate in "$display" wayland-0; do
      if [ -S "$dir/$candidate" ]; then
        LAUNCHER_PLATFORM_WAYLAND_DIR="$dir"
        LAUNCHER_PLATFORM_WAYLAND_DISPLAY="$candidate"
        LAUNCHER_PLATFORM_WAYLAND_SOCKET="$dir/$candidate"
        return 0
      fi
    done
  done
  # Only infer a numbered socket in the current user's runtime directories.
  # Never guess between multiple compositors or scan unrelated users' dirs.
  local found=""
  for dir in "${XDG_RUNTIME_DIR:-}" "/run/${uid}-runtime-dir" "/var/run/${uid}-runtime-dir"; do
    [ -n "$dir" ] && [ -d "$dir" ] || continue
    found=""
    for candidate in "$dir"/wayland-[0-9]*; do
      case "${candidate##*/wayland-}" in *[!0-9]*) continue ;; esac
      [ -S "$candidate" ] || continue
      if [ -n "$found" ]; then
        found=""
        return 1
      fi
      found=$candidate
    done
    if [ -n "$found" ]; then
      LAUNCHER_PLATFORM_WAYLAND_DIR=$dir
      LAUNCHER_PLATFORM_WAYLAND_DISPLAY=${found##*/}
      LAUNCHER_PLATFORM_WAYLAND_SOCKET=$found
      return 0
    fi
  done
  return 1
}

# Prefer a live compositor over a firmware-name guess. In particular, /run
# must replace an inherited stale runtime dir when that is where the socket is.
# This selects a backend; Weston, not the game, owns its output rotation.
launcher_platform_display() {
  if launcher_platform_find_wayland_socket; then
    [ -z "$LAUNCHER_PLATFORM_WAYLAND_DIR" ] || export XDG_RUNTIME_DIR="$LAUNCHER_PLATFORM_WAYLAND_DIR"
    export WAYLAND_DISPLAY="$LAUNCHER_PLATFORM_WAYLAND_DISPLAY" SDL_VIDEODRIVER=wayland
    unset LIBGL_FB
    return 0
  fi
  # Do not overwrite a firmware-provided KMS, Mali or X11 backend. Only
  # discard a dead Wayland selection; SDL can then choose its native backend.
  if [ "${SDL_VIDEODRIVER:-}" = wayland ]; then unset SDL_VIDEODRIVER; fi
  unset WAYLAND_DISPLAY
  return 1
}

launcher_platform_resolution() {
  local width="${DISPLAY_WIDTH:-}" height="${DISPLAY_HEIGHT:-}" size
  case "$width:$height" in
    *[!0-9:]*|:*|*:) ;;
    *)
      if [ "$width" -gt 0 ] && [ "$height" -gt 0 ]; then
        # PortMaster's Loong probe can fall back to its generic 640x480 even
        # though the shared Wayland output is the landscape form of the panel.
        # Treat that exact known fallback as a hint, not a verified size.
        if [ "${CFW_NAME:-}" = Loong ] && [ "${SDL_VIDEODRIVER:-}" = wayland ] &&
           [ "$width:$height" = "640:480" ]; then
          size=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null) || size=""
          if [ "$size" = "720,960" ]; then
            width=960
            height=720
          fi
        fi
        export DISPLAY_WIDTH="$width" DISPLAY_HEIGHT="$height"
        return 0
      fi ;;
  esac
  size=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null) || size=""
  case "$size" in
    *,*) width="${size%,*}"; height="${size#*,}" ;;
    *) width=0; height=0 ;;
  esac
  case "$width:$height" in
    *[!0-9:]*|:*|*:) width=0; height=0 ;;
  esac
  if [ "$width" -le 0 ] || [ "$height" -le 0 ]; then
    width="${1:-640}"; height="${2:-480}"
  elif [ "${CFW_NAME:-}" = Loong ] && [ "${SDL_VIDEODRIVER:-}" = wayland ] &&
       [ "$height" -gt "$width" ]; then
    # Only this known firmware's raw fb fallback needs a landscape size.
    # Never transpose an arbitrary Wayland output or an already supplied size.
    size="$width"; width="$height"; height="$size"
  fi
  export DISPLAY_WIDTH="$width" DISPLAY_HEIGHT="$height"
}

# Exact device-tree entries, never a firmware-name or partial-model guess.
launcher_platform_matches_compatible() {
  local compatible_file="${2:-/proc/device-tree/compatible}"
  [ -r "$compatible_file" ] || return 1
  LC_ALL=C tr '\000' '\n' < "$compatible_file" | LC_ALL=C grep -Fxq -- "$1"
}

# Opt-in for direct DRM ports. Stopping ES in its own service would also
# kill the launcher. Re-enter under the original uid, before taking locks.
launcher_platform_es_handoff() {
  local unit="portkit-es-$$.service" uid n
  [ -z "${PORTKIT_ES_UNIT:-}" ] || return 0
  launcher_platform_matches_compatible rockchip,rk3562 || return 0
  launcher_platform_find_wayland_socket && return 0
  case "${DISPLAY:-}" in
    :*) n=${DISPLAY#:}; [ ! -S "/tmp/.X11-unix/X${n%%.*}" ] || return 0 ;;
    ?*) return 0 ;;
  esac
  command -v systemd-run >/dev/null || return 0
  systemctl is-active --quiet emulationstation.service 2>/dev/null || return 0
  uid=$(id -u) || return 1
  set -- systemd-run --unit="$unit" --collect --wait --uid="$uid" \
    --setenv="PORTKIT_ES_UNIT=$unit" --setenv="HOME=$HOME" \
    --setenv="XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}" \
    /bin/bash "$@"
  if [ "$uid" != 0 ]; then set -- sudo -n "$@"; fi
  "$@"
  exit $?
}

launcher_platform_es_control() {
  if [ "$(id -u)" = 0 ]; then systemctl "$1" emulationstation.service
  else sudo -n systemctl "$1" emulationstation.service; fi
}

# Only the detached service, after installing cleanup and locking the game,
# may stop the frontend. Never trust an inherited marker alone.
launcher_platform_es_acquire() {
  [ -n "${PORTKIT_ES_UNIT:-}" ] || return 0
  [[ "$PORTKIT_ES_UNIT" =~ ^portkit-es-[0-9]+[.]service$ ]] || return 1
  grep -Fq "/$PORTKIT_ES_UNIT" /proc/self/cgroup || return 1
  launcher_platform_matches_compatible rockchip,rk3562 || return 1
  # A restricted sudo policy must allow restoration before we give up ES.
  if [ "$(id -u)" != 0 ]; then
    sudo -n -l systemctl start emulationstation.service >/dev/null || return 1
  fi
  systemctl is-active --quiet emulationstation.service || return 1
  LAUNCHER_ES_RESTORE=1
  if ! launcher_platform_es_control stop; then
    if systemctl is-active --quiet emulationstation.service; then LAUNCHER_ES_RESTORE=0; fi
    return 1
  fi
  unset DISPLAY WAYLAND_DISPLAY
  export SDL_VIDEO_DRIVER=kmsdrm SDL_VIDEODRIVER=kmsdrm
  LAUNCHER_ES_KMS=1
}

# Keep PortMaster's bindings. An existing GUID can still lack a button D-pad.
# Only fill unclaimed inputs, never mix a firmware hat with button directions.
launcher_platform_sdl_mappings() {
  local fallback=$1 db merged
  export SDL_GAMECONTROLLERCONFIG_FILE="${SDL_GAMECONTROLLERCONFIG_FILE:-$controlfolder/gamecontrollerdb.txt}"
  export SDL_GAMECONTROLLERCONFIG="${sdl_controllerconfig:-${SDL_GAMECONTROLLERCONFIG:-}}"
  [ -s "$fallback" ] || return 0
  db=$SDL_GAMECONTROLLERCONFIG_FILE
  [ -r "$db" ] || db=/dev/null
  merged=$(LC_ALL=C awk -F, '
    function add(line) { if (line != "") print line }
    function patch(line, id,    fields,n,i,key,button) {
      if (line ~ /,dp(up|down|left|right):[^b]/) return line
      n=split(defaults[id],fields,",")
      for (i=3;i<=n;i++) {
        if (fields[i] !~ /^dp(up|down|left|right):b[0-9]+$/) continue
        split(fields[i],pair,":")
        key=pair[1]; button=pair[2]
        if (index(line,"," key ":") || index(line ",",":" button ",")) continue
        if (line !~ /,$/) line=line ","
        line=line fields[i] ","
      }
      return line
    }
    { sub(/\r$/, "") }
    FILENAME==ARGV[1] {
      if (length($1)==32 && $1 ~ /^[[:xdigit:]]+$/) defaults[tolower($1)]=$0
      next
    }
    tolower($1) in defaults && ($0 !~ /,platform:/ || /,platform:Linux,/) {
      firmware[tolower($1)]=$0
    }
    END {
      n=split(ENVIRON["SDL_GAMECONTROLLERCONFIG"],lines,"\n")
      for (i=1;i<=n;i++) {
        id=tolower(substr(lines[i],1,32))
        if (id in defaults && substr(lines[i],33,1)==",") {
          add(patch(lines[i],id))
          delete defaults[id]
        } else add(lines[i])
      }
      for (id in defaults) {
        if (!(id in firmware)) add(defaults[id])
        else {
          updated=patch(firmware[id],id)
          if (updated!=firmware[id]) add(updated)
        }
      }
    }' "$fallback" "$db") || return 0
  export SDL_GAMECONTROLLERCONFIG="$merged"
}

launcher_platform_resume_input() {
  # Legacy PortMaster helpers can leave these firmware input daemons stopped.
  # Keep that workaround here, not in Unity or an individual game. Running
  # daemons are untouched; no locks are deleted and no service is restarted.
  local proc executable state
  for proc in /proc/[0-9]*; do
    executable=$(readlink "$proc/exe" 2>/dev/null) || continue
    case "${executable##*/}" in input-event-daemon|loong_input) ;; *) continue ;; esac
    state=$(awk '/^State:/ { print $2 }' "$proc/status" 2>/dev/null)
    [ "$state" = T ] || continue
    kill -CONT "${proc##*/}" 2>/dev/null || true
  done
}

launcher_platform_prepare_game() {
  launcher_platform_display || true
  pm_platform_helper "$@"
  launcher_platform_resume_input
}

# Keep the existing Loong Godot launch identity in the compatibility layer.
# Use in the game's subshell so exec never replaces the cleanup owner.
launcher_platform_exec() {
  if [ "${CFW_NAME:-}" = Loong ]; then
    exec -a unityloader "$@"
  else
    exec "$@"
  fi
}

launcher_platform_finish() {
  launcher_platform_resume_input
  launcher_platform_release_display
  pm_finish
}

# Run cleanup in a subshell so firmware pm_finish hooks that call exit cannot
# overwrite the caller's exit status, while still clearing parent lease state.
launcher_platform_run_finish() {
  ( launcher_platform_finish ) || true
  LAUNCHER_PLATFORM_RUNNERS=""
}

# An explicit port request for exclusive DRM access. Compositor sessions do
# not need this. Track only the runner stopped by this launch for restoration.
launcher_platform_can_acquire_display() {
  # Recovery support belongs beside its implementation below. It is not a
  # driver whitelist: any existing display may use the ordinary native probe.
  [ "${CFW_NAME:-}" = TrimUI ] && launcher_platform_matches_compatible allwinner,a523
}

launcher_platform_acquire_display() {
  local runner main
  launcher_platform_display && return 0
  launcher_platform_can_acquire_display || {
    echo '[launcher] no verified frontend recovery adapter' >&2
    return 1
  }
  # Hold the restart loop even while MainUI is absent. In particular, the
  # probe may just have resumed it: returning early in that gap lets MainUI
  # restart alongside the game and consume its DRM ownership and RAM.
  for runner in $(pidof runtrimui.sh 2>/dev/null); do
    case "$runner" in ''|*[!0-9]*) continue ;; esac
    if kill -STOP "$runner" 2>/dev/null; then
      LAUNCHER_PLATFORM_RUNNERS="${LAUNCHER_PLATFORM_RUNNERS:-} $runner"
    fi
  done
  [ -n "${LAUNCHER_PLATFORM_RUNNERS:-}" ] || {
    echo '[launcher] cannot hold the verified frontend restart loop' >&2
    return 1
  }
  main=$(pidof MainUI 2>/dev/null) || main=
  for main in $main; do
    case "$main" in ''|*[!0-9]*) continue ;; esac
    kill -KILL "$main" 2>/dev/null || true
  done
  sleep 1
}

launcher_platform_release_display() {
  if [ "${LAUNCHER_ES_RESTORE:-0}" = 1 ]; then
    LAUNCHER_ES_RESTORE=0
    LAUNCHER_ES_KMS=0
    launcher_platform_es_control start || echo '[launcher] failed to restore EmulationStation' >&2
  fi
  local runner
  for runner in ${LAUNCHER_PLATFORM_RUNNERS:-}; do
    kill -CONT "$runner" 2>/dev/null || true
  done
  LAUNCHER_PLATFORM_RUNNERS=""
}
