#!/bin/bash
set -euo pipefail
package=${1:?Usage: package.sh /path/to/仙剑98重置版.zip}
export PAL_PACKAGE="$(cd "$(dirname "$package")" && pwd)/$(basename "$package")"
cd "$(dirname "$0")"
exec bash ../../_kit/dist_port_zip.sh pal98hd
