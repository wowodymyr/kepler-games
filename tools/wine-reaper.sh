#!/bin/bash
# Stops Wine when no Windows program is left: only Wine's own system processes remain
# (services, winedevice, explorer, ...). Kepler Games runs it every 10 s from a LaunchAgent.
# Usage: wine-reaper.sh <wine bin dir> <prefix> <log dir>
WINEBIN="$1"; PREFIX="$2"; LOGDIR="$3"
[ -x "$WINEBIN/wineserver" ] && [ -d "$PREFIX" ] || exit 0
STATE="$LOGDIR/.wine-reaper-idle"
SYSTEM='^(services|winedevice|plugplay|svchost|explorer|rpcss|lsass|conhost|wineboot|winemenubuilder|tabtip|mscorsvw|rundll32|wmiprvse)\.exe$'

pids=(); user=0
while read -r pid cmd; do
  first="${cmd%% *}"
  base="$(basename "$first" | tr 'A-Z' 'a-z')"
  # A launch in progress (wine / preloader) counts as a running program.
  case "$base" in
    wine|wine64|wine-preloader|wine64-preloader) user=1; continue ;;
  esac
  # Windows processes show their .exe as the first word: "C:\...\x.exe" or "Steam.exe".
  exe="${first##*\\}"; exe="$(echo "$exe" | tr 'A-Z' 'a-z')"
  [[ "$exe" == *.exe ]] || continue
  pids+=("$pid")
  [[ "$exe" =~ $SYSTEM ]] || user=1
done < <(ps -axo pid=,command=)

# Nothing of Wine running, or a Windows program is still open: reset and leave.
if [ ${#pids[@]} -eq 0 ] || [ $user -eq 1 ]; then rm -f "$STATE"; exit 0; fi

# Require two idle checks in a row so a program that is just starting is not hit.
mkdir -p "$LOGDIR"
if [ ! -f "$STATE" ]; then touch "$STATE"; exit 0; fi
rm -f "$STATE"

echo "$(date '+%F %T') stopping idle Wine: ${#pids[@]} system processes" >> "$LOGDIR/wine-reaper.log"
WINEPREFIX="$PREFIX" DYLD_FALLBACK_LIBRARY_PATH="$WINEBIN/../lib:/usr/lib" "$WINEBIN/wineserver" -k 2>/dev/null
sleep 3
# Orphans left without a wineserver never exit on their own.
for p in "${pids[@]}"; do kill -9 "$p" 2>/dev/null; done
