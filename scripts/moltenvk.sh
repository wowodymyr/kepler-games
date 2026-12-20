#!/bin/bash
# MoltenVK (kepler-moltenvk) into $STAGE/moltenvk. Needs Xcode.
source "$(dirname "$0")/common.sh"
done_already moltenvk && exit 0
SRC="$(submodule kepler-moltenvk)"
[ -x "$SRC/fetchDependencies" ] || die "external/kepler-moltenvk is missing: run git submodule update --init"
xcodebuild -version >/dev/null 2>&1 || die "MoltenVK needs Xcode (xcode-select -s /Applications/Xcode.app)"

log "MoltenVK dependencies"
(cd "$SRC" && ./fetchDependencies --macos)
log "Building MoltenVK"
make -C "$SRC" macos

rm -rf "$STAGE/moltenvk"; mkdir -p "$STAGE/moltenvk"
cp "$SRC/Package/Release/MoltenVK/dynamic/dylib/macOS/libMoltenVK.dylib" "$STAGE/moltenvk/"
# Not a portability driver: Wine and DXVK do not enable portability enumeration.
cat > "$STAGE/moltenvk/MoltenVK_icd.json" <<JSON
{
    "file_format_version": "1.0.0",
    "ICD": {
        "library_path": "./libMoltenVK.dylib",
        "api_version": "1.4.0",
        "is_portability_driver": false
    }
}
JSON
cp "$SRC/LICENSE" "$STAGE/moltenvk/LICENSE"

stamp moltenvk
