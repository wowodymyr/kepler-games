# Third-party components

Kepler Games.app bundles the following software. Each keeps its own license; the
source of every bundled build is public (forks linked below, the rest pinned in
`scripts/versions.sh`).

| Component | License | Source |
|---|---|---|
| Wine 11.23 + Wine Staging, winevulkan batching, msync (from CrossOver 26 sources) | LGPL 2.1 or later | [wowodymyr/kepler-wine](https://github.com/wowodymyr/kepler-wine) (branch `kepler`) |
| MoltenVK 1.4.2 with Kepler/OCLP fixes | Apache 2.0 | [wowodymyr/kepler-moltenvk](https://github.com/wowodymyr/kepler-moltenvk) |
| SPIRV-Cross with Kepler options (built into MoltenVK) | Apache 2.0 | [wowodymyr/kepler-spirv-cross](https://github.com/wowodymyr/kepler-spirv-cross) |
| DXVK 2.6.2 with gplasync (by Ph42oN) and Kepler fixes | zlib | [wowodymyr/kepler-dxvk](https://github.com/wowodymyr/kepler-dxvk) |
| GnuTLS 3.8.14 (with bundled libunistring) | LGPL 2.1 or later | gnutls.org |
| libtasn1 | LGPL 2.1 or later | gnu.org/software/libtasn1 |
| Nettle 3.10.2 | LGPL 3 or GPL 2 | lysator.liu.se/~nisse/nettle |
| GMP 6.3.0 | LGPL 3 or GPL 2 | gmplib.org |
| FreeType 2.15.0 | FreeType License | freetype.org |
| SDL 2.32.10 | zlib | libsdl.org |
| Vulkan Loader 1.4.370 | Apache 2.0 | github.com/KhronosGroup/Vulkan-Loader |

Steam is not bundled: the setup assistant downloads Valve's installer from Valve's
servers when you ask it to.
