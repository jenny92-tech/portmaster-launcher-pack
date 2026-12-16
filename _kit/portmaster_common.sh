#!/bin/bash
# INPUT:  launcher_platform.sh、PortMaster control.txt、端口路径、portkit-launcher 与音频工具
# OUTPUT: audio_setup(), memory_tuning(), install_exit_trap(), portkit_launcher(), run_love_launcher_ui()
# POS:    提供跨引擎的掌机环境准备和普通 LÖVE 启动器生命周期管理
# SPDX-License-Identifier: CC-BY-NC-SA-4.0
# Copyright (c) 2025-2026 jenny92-tech
#
# PortMaster device-generic helpers — engine-agnostic, usable by ANY port
# (Unity, Godot, native …). A pure FUNCTION LIBRARY: no top-level side effects.
# Source it from a launcher AFTER the launcher's own preamble has set up
# controlfolder / GAMEDIR / CONFDIR and sourced control.txt.
#
# Variables the functions read (set by the launcher preamble):
#   PORT_NAME, LOG_PREFIX, GAMEDIR, CONFDIR
#
# Provides: audio_setup, memory_tuning, install_exit_trap

# ── Audio — branch by system, each does its own thing, neither touches the
# other. The pulseaudio + XDG_RUNTIME_DIR dance is a TrimUI-class workaround;
# MiniLoong must be left alone or its wayland breaks. ─────────────────────
audio_setup() {
  # MiniLoong (CFW=Loong, wayland/weston): the OS already runs audio AND sets
  # XDG_RUNTIME_DIR pointing at the wayland socket (/run). Touch NEITHER:
  # starting pulse is unneeded, and overriding XDG_RUNTIME_DIR cuts the loader
  # off from wayland → HK black screen / heishenhua 90° rotation (game would
  # fall back to GBM-direct, bypassing weston's transform=rotate-90).
  if [ "${CFW_NAME:-}" = "Loong" ] || launcher_platform_display; then
    echo "$LOG_PREFIX system compositor/audio environment preserved"
    return
  fi

  # TrimUI-class (KMSDRM, hw-exclusive ALSA, system does NOT set
  # XDG_RUNTIME_DIR): SDL + the Unity thunk both snd_pcm_open the hw device; the
  # 2nd blocks forever → black-screen hang. Run pulseaudio to mix, and give it a
  # writable runtime dir for its socket (the only reason we set XDG here).
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/xdg-${PORT_NAME}}"
  mkdir -p "$XDG_RUNTIME_DIR" 2>/dev/null && chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null
  local pulse_ready=0 pulse_socket
  if command -v pactl >/dev/null 2>&1 && pactl info >/dev/null 2>&1; then
    pulse_ready=1
  fi

  if [ "$pulse_ready" = 1 ]; then
    echo "$LOG_PREFIX pulse/pipewire daemon already up"
  elif pgrep -x pulseaudio >/dev/null 2>&1 || pgrep -x pipewire-pulse >/dev/null 2>&1; then
    echo "$LOG_PREFIX pulse/pipewire daemon already up; locating its socket"
  elif command -v pulseaudio >/dev/null 2>&1; then
    pulseaudio --start --exit-idle-time=-1 >/dev/null 2>&1
    sleep 1
  else
    echo "$LOG_PREFIX no pulseaudio on this CFW — direct ALSA (double-open may hang)"
  fi

  if [ "$pulse_ready" = 0 ] && command -v pactl >/dev/null 2>&1; then
    if pactl info >/dev/null 2>&1; then
      pulse_ready=1
    else
      for pulse_socket in /tmp/xdg-*/pulse/native; do
        [ -S "$pulse_socket" ] || continue
        if PULSE_SERVER="unix:$pulse_socket" pactl info >/dev/null 2>&1; then
          export PULSE_SERVER="unix:$pulse_socket"
          pulse_ready=1
          echo "$LOG_PREFIX pulse socket -> $pulse_socket"
          break
        fi
      done
    fi
  fi

  if [ "$pulse_ready" = 1 ]; then
    # Some TrimUI SDL builds omit the native PulseAudio backend entirely.
    # Use ALSA's Pulse plugin when installed: this still mixes through Pulse,
    # and must not fall back to opening the exclusive hardware PCM directly.
    if [ -r /usr/lib/alsa-lib/libasound_module_pcm_pulse.so ] &&
       [ -r /usr/share/alsa/alsa.conf.d/50-pulseaudio.conf ]; then
      export SDL_AUDIODRIVER=alsa
      # SDL 2 reads AUDIODEV; SDL_AUDIO_ALSA_DEFAULT_DEVICE is SDL 3-only.
      export AUDIODEV=pulse
      echo "$LOG_PREFIX SDL audio: ALSA -> PulseAudio"
    else
      export SDL_AUDIODRIVER=pulseaudio
    fi
  else
    echo "$LOG_PREFIX pulse unavailable — direct ALSA (double-open may hang)"
    return
  fi

  if ! pactl list short sinks 2>/dev/null | grep -qv auto_null; then
    pactl load-module module-alsa-sink device=default tsched=0 >/dev/null 2>&1
    local sink
    sink=$(pactl list short sinks 2>/dev/null | grep -v auto_null | head -1 | awk '{print $2}')
    [ -n "$sink" ] && pactl set-default-sink "$sink" >/dev/null 2>&1
    echo "$LOG_PREFIX pulse -> ALSA default ($sink)"
  fi
}

# ── Memory tuning for 1 GB-RAM handhelds. TODO(measure): confirm RSS delta on
# device before trusting these. MALLOC_* are honored by glibc; ARENA_MAX=2 is
# the solid one (caps per-thread malloc arenas). GC_* are read by the game's
# Boehm GC (libmonobdwgc-2.0) — effect unverified on this Mono variant. ───
memory_tuning() {
  export MALLOC_ARENA_MAX=2
  export MALLOC_TRIM_THRESHOLD_=131072
  export MALLOC_MMAP_THRESHOLD_=131072
  # Boehm GC (IL2CPP runtime uses libgc) — unmap freed pages back to OS
  export GC_FORCE_UNMAP_ON_GCOLLECT=1
  export GC_UNMAP_THRESHOLD=1
}

# ── dmesg capture on exit (OOM-kill / segfault evidence) ────────────────
# Cheap one-shot: dumps the kernel ring buffer tail on exit so an OOM-kill /
# segfault leaves a post-mortem in dmesg_exit.log. (The periodic background
# sync was removed — a system-wide sync() every 1s risked I/O micro-stutter
# and only protected the debug log; the single sync here flushes it on exit.)
install_exit_trap() {
  trap '
    launcher_exit_status=$?
    launcher_platform_release_display
    launcher_platform_finish_log "$launcher_exit_status"
    if launcher_platform_log_needed "$launcher_exit_status"; then
      dmesg 2>/dev/null | tail -100 > "$GAMEDIR/dmesg_exit.log" 2>&1 || \
          echo "(dmesg unreadable)" > "$GAMEDIR/dmesg_exit.log"
    fi
    sync
  ' EXIT INT TERM
}

# ── LÖVE stage-1 UI ──────────────────────────────────────────────────────
# Run the shared settings UI and point stage-2 at `$LAUNCH_ENV`.
#
# UI files live in $GAMEDIR/love_ui/ (main.lua/kit.lua/conf.lua/ui.gptk/
# launcher_bg.png). The CJK font is taken from PortMaster's own NotoSansSC and
# passed to LÖVE by its validated real path (see _kit/love/README.md).
# Exit codes: 0 = back to menu, 42 = start game.

_love_provide_font() {
  local ui_dir="$1" out="$1/font.ttf" std="${PM_RESOURCE_DIR:-$controlfolder/resources}"
  unset LOVE_FONT_PATH
  if LOVE_FONT_PATH=$(portkit_launcher font provision \
      --candidate "$std/NotoSansSC-Regular.ttf" \
      --candidate "$controlfolder/pylibs/resources/NotoSansSC-Regular.ttf" \
      --candidate "$out" \
      --tar-xz "$controlfolder/pylibs/pylibs/resources/NotoSans.tar.xz" \
      --tar-xz "$controlfolder/pylibs/resources/NotoSans.tar.xz" \
      --zip "$controlfolder/pylibs.zip" \
      --output "$std/NotoSansSC-Regular.ttf" \
      --output "$out"); then
    export LOVE_FONT_PATH
    echo "$LOG_PREFIX font -> $LOVE_FONT_PATH"
    return 0
  fi
  unset LOVE_FONT_PATH
  echo "$LOG_PREFIX WARN: PortKit could not provide a CJK font"
  return 1
}

portkit_launcher() {
  "${PORTKIT_LAUNCHER_BIN_OVERRIDE:-$GAMEDIR/bin/portkit-launcher}" "$@"
}

# run_love_launcher_ui [ui_dir]   (default $GAMEDIR/love_ui)
# Sets launcher_exit and LAUNCH_ENV.
run_love_launcher_ui() {
  local ui_dir="${1:-$GAMEDIR/love_ui}" love_txt
  if [ -d "$ui_dir" ]; then
    ui_dir="$(cd "$ui_dir" && pwd -P)" || exit 1
  fi
  LAUNCH_ENV="$ui_dir/launch_config.env"
  love_txt=$(portkit_launcher runtime latest-love --root "$controlfolder/runtimes" 2>/dev/null || true)
  if [ -z "$love_txt" ] || [ ! -f "$ui_dir/main.lua" ]; then
    echo "$LOG_PREFIX no love runtime / main.lua — skipping settings UI, using current config"
    LAUNCH_ENV=""
    launcher_exit=1
    return
  fi
  _love_provide_font "$ui_dir" || true
  # The UI rewrites this file on confirm. A crash or missing saved environment
  # stops launch; an unavailable UI keeps the current TOML without sourcing it.
  rm -f "$LAUNCH_ENV" || { echo "$LOG_PREFIX cannot replace launcher settings: $LAUNCH_ENV"; exit 1; }
  (   # Display env stays in this subshell — leaking it breaks the stage-2 game.
    export LOVE_IDENTITY="${PORT_NAME:-portmaster}_launcher"
    export LOVE_WINDOW_TITLE="${PORT_NAME:-PortMaster} Launcher"
    if [ -n "${LOVE_FONT_PATH:-}" ]; then export LOVE_FONT_PATH; else unset LOVE_FONT_PATH; fi
    source "$love_txt"
    # Use the port's executable UI cache, including existing Unity sidecars.
    local cached_love="${LAUNCHER_UI_RUNTIME_DIR:-${UNITY_RUNTIME_DIR:-}}/love/love.aarch64"
    if [ -x "$cached_love" ]; then
      export LOVE_BINARY="$cached_love"
      export LD_LIBRARY_PATH="${cached_love%/*}/libs.aarch64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    fi
    export LIBGL_ES=2 LIBGL_GL=21
    if launcher_platform_display; then
      echo "$LOG_PREFIX love display=wayland ($XDG_RUNTIME_DIR/$WAYLAND_DISPLAY)"
    else
      # LÖVE's runtime owns its framebuffer backend independently of the
      # game's SDL build; keep this reset confined to the UI subshell.
      unset SDL_VIDEODRIVER WAYLAND_DISPLAY
      export LIBGL_FB=4; [ ! -e "/dev/dri/card0" ] && export LIBGL_FB=2
      echo "$LOG_PREFIX love display=kms FB=$LIBGL_FB"
    fi
    local gpid=
    if [ "${LAUNCHER_UI_NATIVE_GAMEPAD:-0}" = 1 ]; then
      export LAUNCHER_UI_NATIVE_GAMEPAD=1 SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1
      export SDL_GAMECONTROLLERCONFIG_FILE="$controlfolder/gamecontrollerdb.txt"
    else
      $GPTOKEYB "$LOVE_GPTK" -c "$ui_dir/ui.gptk" &
      gpid=$!
      pm_platform_helper "$LOVE_GPTK" 2>/dev/null || true
    fi
    cd "$ui_dir" || exit 1
    if [ -x "$cached_love" ]; then
      "$cached_love" "$ui_dir"
    else
      $LOVE_RUN "$ui_dir"
    fi
    local le=$?
    if [ -n "$gpid" ]; then kill "$gpid" 2>/dev/null; wait "$gpid" 2>/dev/null; fi
    exit $le
  )
  launcher_exit=$?
  unset LOVE_FONT_PATH
  if [ "$launcher_exit" = "0" ]; then
    echo "$LOG_PREFIX launcher: back to menu"
    launcher_platform_finish; exit 0
  elif [ "$launcher_exit" != "42" ]; then
    echo "$LOG_PREFIX launcher failed ($launcher_exit) — game not started"
    launcher_platform_finish; exit 1
  elif [ ! -s "$LAUNCH_ENV" ]; then
    echo "$LOG_PREFIX launcher did not save settings at $LAUNCH_ENV — game not started"
    launcher_platform_finish; exit 1
  fi
}
