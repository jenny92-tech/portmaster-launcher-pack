#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
package=${PAL_PACKAGE:?Set PAL_PACKAGE to the upstream PortMaster ZIP}
stage=$(mktemp -d "$PWD/.stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/pal98hd_jhaizhou"
python3 -m zipfile -e "$package" "$stage"
mv "$stage/pal98hd_linux" "$app"
mv "$stage/仙剑98重置版.sh" "$app/run-engine"
grep -q PAL_PORT_DIR "$app/run-engine" || { echo "PortMaster package lacks PAL_PORT_DIR" >&2; exit 1; }
grep -F ',rk3562-joystick,' ../appmanager/portable/share/gamecontrollerdb.txt > "$app/gamecontroller-fallback.txt"
chmod 755 "$app/run-engine" "$app/sdlpal-direct"
# The shipped data directory must be empty apart from placement instructions.
test -z "$(find "$app/data" -mindepth 1 ! -name README.txt -print -quit)"
wsi=../../_kit/compat/vulkan-wsi-arm64-wayland
mkdir -p "$app/vulkan-wsi"
cp "$wsi"/{libVkLayer_window_system_integration.so,VkLayer_window_system_integration.json,LICENSE} "$app/vulkan-wsi/"
bash ../../_kit/assemble.sh src/launcher.sh "$stage/Je-仙剑98HD-jhaizhou.sh"
bash ../../_kit/stage_portkit_launcher.sh "$app"
bash ../../_kit/stage_love_ui.sh "$app/love_ui"
cp love/main.lua "$app/love_ui/"
cp Je-仙剑98HD-jhaizhou.png "$stage/Je-仙剑98HD-jhaizhou.png"
cp -R artwork "$app/artwork"
cp Je-仙剑98HD-jhaizhou.png "$app/artwork/双人紫猫.png"
test -s "$app/lib/libSDL3.so.0"
chmod 755 "$stage/Je-仙剑98HD-jhaizhou.sh"
python3 ../../_kit/port_json.py manifest.json "$stage" pal98hd
python3 ../../_kit/build_info.py manifest.json "$stage"
if [ -d dist ]; then mv dist "$stage.previous"; fi
mv "$stage" dist
rm -rf "$stage.previous"
