#!/bin/bash
# Kepler Games.app: the launcher plus everything in $STAGE as its Resources.
source "$(dirname "$0")/common.sh"
VERSION="$(cat "$ROOT/VERSION")"
APP="$BUILD/Kepler Games.app"
for d in wine moltenvk dxvk tools; do [ -d "$STAGE/$d" ] || die "stage $d is missing: build it first"; done

log "Building the launcher"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -O -parse-as-library -target "x86_64-apple-macos$MACOS_MIN" \
	-o "$APP/Contents/MacOS/KeplerGames" "$ROOT"/launcher/Sources/*.swift

log "Icon"
ICON="$WORK/icon"; rm -rf "$ICON"; mkdir -p "$ICON/AppIcon.iconset"
xcrun swift "$ROOT/launcher/make-icon.swift" "$ICON/icon.png"
for s in 16 32 128 256 512; do
	sips -z $s $s "$ICON/icon.png" --out "$ICON/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
	sips -z $((s*2)) $((s*2)) "$ICON/icon.png" --out "$ICON/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICON/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Kepler Games</string>
  <key>CFBundleDisplayName</key><string>Kepler Games</string>
  <key>CFBundleIdentifier</key><string>io.github.wowodymyr.keplergames</string>
  <key>CFBundleExecutable</key><string>KeplerGames</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MACOS_MIN</string>
  <key>LSArchitecturePriority</key><array><string>x86_64</string></array>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

log "Bundling Wine, MoltenVK, DXVK and tools"
for d in wine moltenvk dxvk tools; do ditto "$STAGE/$d" "$APP/Contents/Resources/$d"; done
cp "$ROOT/LICENSE" "$ROOT/THIRD_PARTY.md" "$APP/Contents/Resources/"

log "Signing (ad hoc)"
codesign --force --deep --sign - "$APP" 2>/dev/null
echo "$APP"
