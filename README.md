# Kepler Games

Run Windows games on Intel Macs with **NVIDIA Kepler** graphics (GT 650M, GT 750M,
GTX 680MX, GTX 775M, GTX 780M, …) on macOS installed with
[OpenCore Legacy Patcher](https://dortania.github.io/OpenCore-Legacy-Patcher/).

Kepler Games is a launcher with everything it needs built in:

- **Wine 11.23** with Wine Staging, msync (Mach-semaphore synchronization, much less
  wineserver overhead) and batched Vulkan command calls.
- **MoltenVK** patched for the old Metal driver OCLP installs: the stock MoltenVK
  picks features by macOS version and fails on Kepler.
- **DXVK 2.6.2** (Direct3D 8–11 on Vulkan) with async pipeline compilation and fixes
  for MoltenVK on Kepler.
- A setup assistant that creates the Wine prefix, installs DXVK and Steam, and
  patches Steam's web helper so the Steam window is not black under Wine.

Requires **macOS 12 or later** on an Intel Mac. It is only tested on a GT 750M; other GPUs may work, but the fixes
target Kepler.

## Install

Download `KeplerGames-<version>.pkg` from
[Releases](https://github.com/wowodymyr/kepler-games/releases) and open it. The
package is not signed with an Apple Developer ID: if macOS refuses to open it,
right-click it and choose **Open**.

Then open **Kepler Games** from Applications and follow the setup assistant.

## Using it

- **Play** starts a game; the slider button opens its settings (HUDs, async
  shaders, vsync, Direct3D 11.1, extra environment variables).
- **Import from Steam** adds the games installed in the prefix's Steam.
- **+** adds any `.exe` inside the prefix's `drive_c`.
- **Quit All** stops every Windows program in the prefix.
- Logs are in `~/Library/Logs/Kepler Games`.

## Build from source

Needs an Intel Mac with Xcode (for MoltenVK and the launcher) and an internet
connection. Everything else (llvm-mingw, meson, cmake, bison, pkgconf, glslang
and the libraries Wine loads) is downloaded at pinned versions and built into
`build/`.

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/wowodymyr/kepler-games.git
cd kepler-games
./build.sh            # all stages; about two hours on a 4-core Haswell
```

The result is `build/Kepler Games.app` and `dist/KeplerGames-<version>.pkg`.
Stages can be run alone (`./build.sh wine`), finished stages are skipped
(`FORCE=1 ./build.sh dxvk` rebuilds one).

| Stage | What it builds |
|---|---|
| `toolchain` | meson, ninja, cmake, llvm-mingw, bison, pkgconf, glslang |
| `deps` | gnutls, libtasn1, nettle, gmp, freetype, SDL2, Vulkan loader for macOS 12 |
| `wine` | `external/kepler-wine` |
| `moltenvk` | `external/kepler-moltenvk` (and its SPIRV-Cross) |
| `dxvk` | `external/kepler-dxvk`, 64- and 32-bit |
| `tools` | Steam web helper wrapper, NVAPI stub |
| `app` | the launcher and `Kepler Games.app` |
| `pkg` | the installer package |

## Repositories

| Repo | Base | What changed |
|---|---|---|
| [kepler-wine](https://github.com/wowodymyr/kepler-wine) | wine-11.23 | Wine Staging 11.23, winevulkan per-thread command batching, msync ported from CrossOver 26 |
| [kepler-moltenvk](https://github.com/wowodymyr/kepler-moltenvk) | MoltenVK v1.4.2 | Driver probing instead of OS-version checks, emulation of features the Kepler driver lacks, shader workarounds, CPU overhead |
| [kepler-spirv-cross](https://github.com/wowodymyr/kepler-spirv-cross) | vulkan-sdk-1.4.357.0 | Options MoltenVK-Kepler uses |
| [kepler-dxvk](https://github.com/wowodymyr/kepler-dxvk) | DXVK v2.6.2 | gplasync, fixes for MoltenVK on Kepler |

## License

The launcher, scripts and tools here are MIT licensed. Bundled components keep
their own licenses: see [THIRD_PARTY.md](THIRD_PARTY.md).

Not affiliated with Valve, NVIDIA, CodeWeavers or Apple.
