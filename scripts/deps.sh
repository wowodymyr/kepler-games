#!/bin/bash
# macOS libraries Wine loads at run time, built for the minimum macOS version:
# gnutls (TLS for Windows programs) with gmp and nettle, freetype, SDL2 and the Vulkan loader.
source "$(dirname "$0")/common.sh"
done_already deps && exit 0

export CFLAGS="$MACOS_CFLAGS" CXXFLAGS="$MACOS_CFLAGS"
export CPPFLAGS="-I$DEPS/include" LDFLAGS="-L$DEPS/lib -arch x86_64 -mmacosx-version-min=$MACOS_MIN -Wl,-headerpad_max_install_names"

autotools() { # NAME DIR configure-args...
	local name="$1" dir="$2"; shift 2
	log "$dir"
	unpack "$name" "$dir"
	(cd "$WORK/$dir" && ./configure -q --prefix="$DEPS" --disable-static --enable-shared "$@" && make -s -j"$JOBS" && make -s install)
}

autotools gmp-6.3.0.tar.xz gmp --enable-cxx=no --with-pic
autotools nettle-3.10.2.tar.gz nettle --disable-documentation --disable-openssl
autotools libtasn1-4.21.0.tar.gz libtasn1 --disable-doc
autotools gnutls-3.8.14.tar.xz gnutls --sysconfdir=/etc --with-included-unistring --without-p11-kit \
	--without-idn --without-zlib --without-brotli --without-zstd --without-tpm --without-tpm2 \
	--disable-doc --disable-tests --disable-tools --disable-cxx --disable-nls
autotools freetype-2.15.0.tar.xz freetype --without-png --without-harfbuzz --without-brotli --without-bzip2 --with-zlib=yes
autotools SDL2-2.32.10.tar.gz SDL2 --disable-video-x11 --disable-video-opengles --disable-render-metal

log "Vulkan headers and loader"
unpack Vulkan-Headers-vulkan-sdk-1.4.370.0.tar.gz vulkan-headers
cmake -S "$WORK/vulkan-headers" -B "$WORK/vulkan-headers/build" -G Ninja -DCMAKE_INSTALL_PREFIX="$DEPS" >/dev/null
cmake --install "$WORK/vulkan-headers/build" >/dev/null
unpack Vulkan-Loader-vulkan-sdk-1.4.370.0.tar.gz vulkan-loader
cmake -S "$WORK/vulkan-loader" -B "$WORK/vulkan-loader/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$DEPS" -DCMAKE_PREFIX_PATH="$DEPS" -DCMAKE_OSX_ARCHITECTURES=x86_64 \
	-DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_MIN" -DSYSCONFDIR=/usr/local/etc -DBUILD_TESTS=OFF -DUPDATE_DEPS=OFF >/dev/null
cmake --build "$WORK/vulkan-loader/build" -j "$JOBS" >/dev/null
cmake --install "$WORK/vulkan-loader/build" >/dev/null

stamp deps
