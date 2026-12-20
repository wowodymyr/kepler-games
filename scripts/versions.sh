# Pinned third-party sources: name|url|sha256
# shellcheck disable=SC2034
MACOS_MIN=12.0

SOURCES=(
"gmp-6.3.0.tar.xz|https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz|a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898"
"nettle-3.10.2.tar.gz|https://ftp.gnu.org/gnu/nettle/nettle-3.10.2.tar.gz|fe9ff51cb1f2abb5e65a6b8c10a92da0ab5ab6eaf26e7fc2b675c45f1fb519b5"
"libtasn1-4.21.0.tar.gz|https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.21.0.tar.gz|1d8a444a223cc5464240777346e125de51d8e6abf0b8bac742ac84609167dc87"
"gnutls-3.8.14.tar.xz|https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.14.tar.xz|7e2d258071f5db9620aa7ff34259331d004f7beafa3eb18560cfaf60acfbf02a"
"freetype-2.15.0.tar.xz|https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz|93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5"
"SDL2-2.32.10.tar.gz|https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz|5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165"
"pkgconf-3.0.11.tar.gz|https://github.com/pkgconf/pkgconf/archive/refs/tags/pkgconf-3.0.11.tar.gz|d2c8a0965d5b80dcc454cc999ad5edb8bfbc4d8e65cde7a6f19a5cb7ecaf3377"
"bison-3.8.2.tar.xz|https://ftp.gnu.org/gnu/bison/bison-3.8.2.tar.xz|9bba0214ccf7f1079c5d59210045227bcf619519840ebfa80cd3849cff5a5bf2"
"Vulkan-Headers-vulkan-sdk-1.4.370.0.tar.gz|https://github.com/KhronosGroup/Vulkan-Headers/archive/refs/tags/vulkan-sdk-1.4.370.0.tar.gz|e5c30210ffe513138552c12f5e3cc98224c9982df6ed93a4b7c76e7a8524ac1e"
"Vulkan-Loader-vulkan-sdk-1.4.370.0.tar.gz|https://github.com/KhronosGroup/Vulkan-Loader/archive/refs/tags/vulkan-sdk-1.4.370.0.tar.gz|9cee8f35624609197e5d9893867bd49b6be2c527099925bf782c916883abaff3"
"glslang-16.7.0.tar.gz|https://github.com/KhronosGroup/glslang/archive/refs/tags/16.7.0.tar.gz|68b6beb0d4575fdac61b0530a46a427993543124f751fd08954048b4bf6ec04e"
"llvm-mingw-20261215-ucrt-macos-universal.tar.xz|https://github.com/mstorsjo/llvm-mingw/releases/download/20261215/llvm-mingw-20261215-ucrt-macos-universal.tar.xz|b4351e7d29b9b0a706802a29e9006b0c617e06608d8d781d521d463c783bf46c"
)
