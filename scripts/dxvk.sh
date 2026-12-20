#!/bin/bash
# DXVK (kepler-dxvk, with gplasync) into $STAGE/dxvk/{x64,x32}.
source "$(dirname "$0")/common.sh"
done_already dxvk && exit 0
SRC="$(submodule kepler-dxvk)"
[ -f "$SRC/meson.build" ] || die "external/kepler-dxvk is missing: run git submodule update --init --recursive"

rm -rf "$STAGE/dxvk"; mkdir -p "$STAGE/dxvk"
for bits in 64 32; do
	log "Building DXVK ($bits-bit)"
	B="$WORK/dxvk-build$bits"
	rm -rf "$B"
	meson setup "$B" "$SRC" --cross-file "$SRC/build-win$bits.txt" --buildtype release \
		--prefix "$WORK/dxvk-install" --bindir "x$bits" --libdir "x$bits" -Db_ndebug=if-release -Dbuild_id=false >/dev/null
	ninja -C "$B" >/dev/null
	mkdir -p "$STAGE/dxvk/x$bits"
	find "$B/src" -name '*.dll' -maxdepth 2 -exec cp {} "$STAGE/dxvk/x$bits/" \;
done
ls "$STAGE/dxvk/x64/d3d11.dll" "$STAGE/dxvk/x32/d3d9.dll" >/dev/null
git -C "$SRC" describe --tags --always > "$STAGE/dxvk/version"
cp "$SRC/LICENSE" "$STAGE/dxvk/LICENSE"

stamp dxvk
