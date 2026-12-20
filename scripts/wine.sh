#!/bin/bash
# Wine (kepler-wine: wine 11.23 + staging + winevulkan batching + msync) into $STAGE/wine,
# with the libraries it loads copied into $STAGE/wine/lib.
source "$(dirname "$0")/common.sh"
done_already wine && exit 0
SRC="$(submodule kepler-wine)"
[ -x "$SRC/configure" ] || die "external/kepler-wine is missing: run git submodule update --init"
B="$WORK/wine-build"

log "Configuring Wine"
mkdir -p "$B"
(cd "$B" && "$SRC/configure" -q --prefix=/usr/local --enable-archs=i386,x86_64 --disable-tests \
	--without-x --without-gstreamer --without-ffmpeg --without-cups --without-sane --without-v4l2 \
	--without-usb --without-pcap --without-krb5 --without-netapi --without-gettext \
	CFLAGS="$MACOS_CFLAGS" CROSSCFLAGS="-O2 $PREFIX_MAP" \
	CPPFLAGS="-I$DEPS/include" \
	LDFLAGS="-L$DEPS/lib -arch x86_64 -mmacosx-version-min=$MACOS_MIN -Wl,-headerpad_max_install_names")
for so in VULKAN FREETYPE GNUTLS SDL2; do
	grep -q "^#define SONAME_LIB$so " "$B/include/config.h" || die "Wine configure did not find lib$(echo "$so" | tr A-Z a-z)"
done

log "Building Wine (this takes a while)"
make -C "$B" -s -j"$JOBS"
# Wine finds its files relative to its own binaries; the configured prefix is only a fallback
# compiled into them, so it is a neutral /usr/local and the install goes through DESTDIR.
rm -rf "$STAGE/wine" "$WORK/wine-destdir"
make -C "$B" -s install-lib DESTDIR="$WORK/wine-destdir"
mv "$WORK/wine-destdir/usr/local" "$STAGE/wine"

log "Bundling Wine's libraries"
LIBS="libgnutls.30.dylib libtasn1.6.dylib libnettle.8.dylib libhogweed.6.dylib libgmp.10.dylib libfreetype.6.dylib libSDL2-2.0.0.dylib libvulkan.1.dylib"
# strip -S drops debug symbols: nettle's assembly keeps its source paths in them.
for l in $LIBS; do cp -L "$DEPS/lib/$l" "$STAGE/wine/lib/$l"; chmod 644 "$STAGE/wine/lib/$l"; strip -S "$STAGE/wine/lib/$l"; done
# Point the libraries at each other next to themselves instead of at the build prefix.
for l in $LIBS; do
	f="$STAGE/wine/lib/$l"
	install_name_tool -id "@loader_path/$l" "$f"
	otool -L "$f" | awk 'NR>1 {print $1}' | { grep "^$DEPS/lib/" || true; } | while read -r dep; do
		install_name_tool -change "$dep" "@loader_path/$(basename "$dep")" "$f"
	done
done
# otool prints each file's own path as a header line; only the indented lines are references.
if otool -L "$STAGE"/wine/lib/*.dylib | grep "^[[:space:]]" | grep -q "$BUILD"; then die "a bundled library still refers to the build directory"; fi

stamp wine
