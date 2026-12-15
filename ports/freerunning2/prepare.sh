#!/bin/bash
# INPUT: private prepared game tree, Rudroid source, ARM64 components
# OUTPUT: portable/ for the shared dist_port_zip.sh
# POS: private Web Player payload staging; no saves, test hooks or logs
set -eu
game=${1:?prepared game}
repo=${2:?Rudroid root}
bin=${3:?ARM64 build output}
out="$(dirname "$0")/portable"
src="$repo/crates/project/unity_loader_web"
[ -f "$game/Test_Data/mainData" ] && [ -f "$bin/legacy-pad" ] || exit 1
[ ! -L "$out" ] || exit 1
if [ -d "$out" ]; then
  [ -f "$out/defaults.toml" ] || exit 1
  rm -rf "$out"
fi
mkdir -p "$out"
cp -R "$game"/{Test.x86_64,Test_Data,box64,glibc,x64,tomli} "$out/"
find "$out/tomli" -name '*.pyc' -delete
cp "$bin"/{legacy-pad,legacy-present.so} "$src"/{session.sh,adapt.py} "$(dirname "$0")/src/player.sh" "$out/"
python3 "$(dirname "$0")/../../_kit/pack/startup_brand.py" web "$out"
cp "$src/config.toml" "$out/defaults.toml"
