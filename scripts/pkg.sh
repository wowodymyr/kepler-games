#!/bin/bash
# dist/KeplerGames-<version>.pkg: installs Kepler Games.app into /Applications.
source "$(dirname "$0")/common.sh"
VERSION="$(cat "$ROOT/VERSION")"
APP="$BUILD/Kepler Games.app"
[ -d "$APP" ] || die "build the app first (scripts/app.sh)"
ID=io.github.wowodymyr.keplergames

log "Package"
P="$WORK/pkg"; rm -rf "$P"; mkdir -p "$P/root/Applications" "$DIST"
ditto "$APP" "$P/root/Applications/Kepler Games.app"
# Install to /Applications even if a copy of the app exists elsewhere.
pkgbuild --analyze --root "$P/root" "$P/component.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$P/component.plist"
pkgbuild --quiet --root "$P/root" --component-plist "$P/component.plist" --identifier "$ID" \
	--version "$VERSION" --install-location / "$P/KeplerGames.pkg"
sed "s/@VERSION@/$VERSION/g; s/@MACOS_MIN@/$MACOS_MIN/g" "$ROOT/pkg/distribution.xml" > "$P/distribution.xml"
mkdir -p "$P/resources"; cp "$ROOT/pkg/welcome.html" "$ROOT/LICENSE" "$P/resources/"
productbuild --quiet --distribution "$P/distribution.xml" --package-path "$P" --resources "$P/resources" \
	"$DIST/KeplerGames-$VERSION.pkg"
echo "$DIST/KeplerGames-$VERSION.pkg"
