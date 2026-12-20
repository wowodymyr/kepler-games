#!/bin/bash
# Small Windows helpers and scripts the app installs into the prefix or runs.
source "$(dirname "$0")/common.sh"
log "Helper tools"
T="$STAGE/tools"; mkdir -p "$T"
x86_64-w64-mingw32-gcc -O2 -s -municode -mwindows -o "$T/steamwebhelper-wrap.exe" "$ROOT/tools/steamwebhelper-wrap/wrap.c"
i686-w64-mingw32-gcc -O2 -s -shared -o "$T/nvapi.dll" "$ROOT/tools/nvapi-stub/nvapi.c"
install -m 755 "$ROOT/tools/wine-reaper.sh" "$T/wine-reaper.sh"
