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
[ -f "$game/Test_Data/mainData" ] || exit 1
# The old binaries accepted only the removed intermediate settings file.
# Fail here instead of shipping a mixed kit that depends on the device image.
for component in legacy-pad legacy-present.so; do
  file="$bin/$component"
  if ! LC_ALL=C grep -aFq LEGACY_TOML "$file" || LC_ALL=C grep -aiFq libcjson "$file"; then
    echo "Rebuild $component with Rudroid HostConfig" >&2
    exit 1
  fi
done
[ ! -L "$out" ] || exit 1
if [ -d "$out" ]; then
  [ -f "$out/defaults.toml" ] || exit 1
  rm -rf "$out"
fi
mkdir -p "$out"
cp -R "$game"/{Test.x86_64,Test_Data,box64,glibc,x64} "$out/"
cp "$bin"/{legacy-pad,legacy-present.so} "$src/session.sh" "$(dirname "$0")/src/player.sh" "$out/"
cp "$(dirname "$0")"/../../_kit/launcher_{platform,linux,weston}.sh "$out/"
python3 "$(dirname "$0")/../../_kit/pack/startup_brand.py" web "$out"
cp "$src/config.toml" "$out/defaults.toml"
