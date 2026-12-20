# Changelog

## 0.1.1

### Steam
- The setup assistant now downloads Steam's client after installing Steam. A fresh
  install used to fail with "failed to load steamui.dll", because the installer only
  puts the bootstrapper in place and the launcher started Steam with `-noverifyfiles`,
  which skips the download.
- Steam's window is drawn on the GPU instead of the CPU: scrolling the store and
  library no longer takes about three CPU cores. Chromium's Direct3D 11 goes
  through Wine's own D3D11 on OpenGL for the web helper only; games stay on DXVK.
  (DXVK makes pages flicker while they scroll here; ANGLE on Vulkan gives a black
  window and ANGLE on OpenGL does not start.)
- Fixed a recurring crash of Steam's web helper in `libcef.dll` that brought up the
  Wine debugger and made Steam stutter: Chromium's stack sampling profiler is turned
  off (`--disable-stack-profiler`).
- A Steam that restarts itself after an update (as `steam.exe`) is now recognised as
  running, and is no longer left behind spinning without a Wine server.

### Display and keyboard
- Retina resolution: Windows programs see the display's full resolution with 200%
  scaling, so Steam is sharp and games can use 2880×1800. Programs are declared
  DPI-aware so Wine does not scale them down to half the resolution.
- A per-game **Retina resolution** switch: off runs the game at half the resolution,
  scaled up by macOS, for games that are too slow at full resolution.
- ⌘ works as Ctrl, so ⌘C / ⌘V / ⌘A copy and paste in Windows programs.
- Both are on by default and can be changed in Kepler Games → Settings.

### Library
- Half-Life engine games (Counter-Strike, Condition Zero, Team Fortress Classic,
  Day of Defeat, Half-Life and others) are imported as `hl.exe -game <mod>`.
  Counter-Strike used to be imported as the dedicated server `hlds.exe`, which
  fails with an assertion. Existing entries like that are repaired by
  **Import from Steam**.
- Dedicated server executables are never picked when guessing a game's exe.

## 0.1.0

First release: Wine 11.23 with Staging, msync and batched Vulkan calls, MoltenVK and
DXVK patched for NVIDIA Kepler, the launcher with its setup assistant, and the pkg
installer.
