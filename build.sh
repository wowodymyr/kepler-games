#!/bin/bash
# Builds Kepler Games and its installer from source.
#   ./build.sh            everything, skipping stages already built
#   ./build.sh wine dxvk  only these stages (FORCE=1 to rebuild a finished stage)
# Stages: toolchain deps wine moltenvk dxvk tools app pkg
set -euo pipefail
cd "$(dirname "$0")"
STAGES=(toolchain deps wine moltenvk dxvk tools app pkg)
[ $# -gt 0 ] && STAGES=("$@")
for s in "${STAGES[@]}"; do
	[ -f "scripts/$s.sh" ] || { echo "unknown stage: $s" >&2; exit 1; }
	bash "scripts/$s.sh"
done
