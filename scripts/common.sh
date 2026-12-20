# Shared settings for the build stages. Sourced, not run.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=versions.sh
source "$ROOT/scripts/versions.sh"

BUILD="${KEPLER_BUILD:-$ROOT/build}"
CACHE="$BUILD/cache"          # downloads and the build toolchain
WORK="$BUILD/work"            # unpacked sources and build trees
DEPS="$BUILD/deps"            # macOS libraries Wine loads (prefix)
STAGE="$BUILD/stage"          # what goes into the app's Resources
DIST="$ROOT/dist"
TOOLS="$CACHE/tools"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"

export MACOSX_DEPLOYMENT_TARGET="$MACOS_MIN"
export DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"
# Only the toolchain we build or download, plus the system: no Homebrew or MacPorts libraries leak in.
export PATH="$TOOLS/bin:$CACHE/venv/bin:$TOOLS/llvm-mingw/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export PKG_CONFIG_PATH="$DEPS/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$DEPS/lib/pkgconfig"

# Source paths end up in binaries (__FILE__, assert and debug strings): map the checkout, under both
# its own name and its resolved one, to a fixed name so no builder's home folder is shipped.
PREFIX_MAP="-ffile-prefix-map=$ROOT=/kepler-games -ffile-prefix-map=$(cd "$ROOT" && pwd -P)=/kepler-games"
MACOS_CFLAGS="-O2 -arch x86_64 -mmacosx-version-min=$MACOS_MIN $PREFIX_MAP"

mkdir -p "$CACHE/src" "$WORK" "$DEPS" "$STAGE" "$TOOLS/bin"

log() { printf '\n\033[1m==> %s\033[0m\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# fetch NAME: downloads a pinned source into $CACHE/src and checks its sha256.
fetch() {
	local entry name url sum file
	for entry in "${SOURCES[@]}"; do
		IFS='|' read -r name url sum <<<"$entry"
		[ "$name" = "$1" ] || continue
		file="$CACHE/src/$name"
		if [ ! -f "$file" ]; then
			log "Downloading $name"
			curl -fL --retry 3 -o "$file.part" "$url"
			mv "$file.part" "$file"
		fi
		[ "$(shasum -a 256 "$file" | cut -d' ' -f1)" = "$sum" ] || die "checksum mismatch for $name (delete $file to download again)"
		echo "$file"
		return
	done
	die "no pinned source called $1"
}

# unpack NAME DIR: fresh copy of a pinned source in $WORK/DIR.
unpack() {
	local file; file="$(fetch "$1")"
	rm -rf "${WORK:?}/$2"; mkdir -p "$WORK/$2"
	tar -xf "$file" -C "$WORK/$2" --strip-components 1
}

# Marks a stage as done so it is skipped next time; delete the stamp to redo it.
stamp() { touch "$BUILD/.done-$1"; }
done_already() { [ -f "$BUILD/.done-$1" ] && [ -z "${FORCE:-}" ]; }

submodule() { echo "$ROOT/external/$1"; }
