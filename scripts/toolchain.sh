#!/bin/bash
# Build tools: meson/ninja/cmake (pip), llvm-mingw (Windows cross compiler), bison, pkgconf, glslang.
source "$(dirname "$0")/common.sh"
done_already toolchain && exit 0

log "Python tools (meson, ninja, cmake)"
[ -x "$CACHE/venv/bin/python3" ] || /usr/bin/python3 -m venv "$CACHE/venv"
"$CACHE/venv/bin/python3" -m pip install -q --upgrade pip
"$CACHE/venv/bin/python3" -m pip install -q "meson==1.11.2" "ninja>=1.11,<2" "cmake>=3.27,<5"

if [ ! -x "$TOOLS/llvm-mingw/bin/x86_64-w64-mingw32-gcc" ]; then
log "llvm-mingw"
rm -rf "$TOOLS/llvm-mingw"; mkdir -p "$TOOLS/llvm-mingw"
tar -xf "$(fetch llvm-mingw-20261215-ucrt-macos-universal.tar.xz)" -C "$TOOLS/llvm-mingw" --strip-components 1
fi

if [ ! -x "$TOOLS/bin/bison" ]; then
log "bison"
unpack bison-3.8.2.tar.xz bison
(cd "$WORK/bison" && ./configure -q --prefix="$TOOLS" && make -s -j"$JOBS" && make -s install)
fi

log "pkgconf"
unpack pkgconf-3.0.11.tar.gz pkgconf
(cd "$WORK/pkgconf" && meson setup build --prefix="$TOOLS" --buildtype=release >/dev/null \
	&& meson install --quiet -C build)
ln -sf pkgconf "$TOOLS/bin/pkg-config"

log "glslang"
unpack glslang-16.7.0.tar.gz glslang
cmake -S "$WORK/glslang" -B "$WORK/glslang/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$TOOLS" -DENABLE_OPT=OFF -DGLSLANG_TESTS=OFF -DENABLE_GLSLANG_BINARIES=ON >/dev/null
cmake --build "$WORK/glslang/build" -j "$JOBS" >/dev/null
cmake --install "$WORK/glslang/build" >/dev/null

stamp toolchain
