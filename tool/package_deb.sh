#!/usr/bin/env bash
# Package a Flutter Linux release bundle as a Debian .deb.
# Usage: tool/package_deb.sh <deb-version> <output.deb> <app-version> [bundle-dir]
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: $0 <deb-version> <output.deb> <app-version> [bundle-dir]" >&2
  exit 2
fi

VERSION="$1"
OUTPUT="$2"
APP_VERSION="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MACHINE="$(uname -m)"
case "$MACHINE" in
  x86_64) ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *)
    echo "Unsupported machine: $MACHINE" >&2
    exit 1
    ;;
esac

if [[ $# -ge 4 ]]; then
  BUNDLE="$4"
elif [[ -d "$ROOT/build/linux/x64/release/bundle" ]]; then
  BUNDLE="$ROOT/build/linux/x64/release/bundle"
elif [[ -d "$ROOT/build/linux/arm64/release/bundle" ]]; then
  BUNDLE="$ROOT/build/linux/arm64/release/bundle"
else
  echo "Linux release bundle not found. Run flutter build linux --release first." >&2
  exit 1
fi

if [[ ! -x "$BUNDLE/orbixa" ]]; then
  echo "Bundle is missing the orbixa executable: $BUNDLE" >&2
  exit 1
fi

# The CMake object tree sits next to the bundle and is no longer needed.
# dpkg-deb writes a second copy of the bundle, and that write fails when
# the runner disk is full.
parent="$(dirname "$BUNDLE")"
if [[ -d "$parent" ]]; then
  find "$parent" -mindepth 1 -maxdepth 1 ! -name "$(basename "$BUNDLE")" -exec rm -rf {} +
fi

if ! command -v dpkg-deb >/dev/null 2>&1; then
  echo "dpkg-deb is required to build the package." >&2
  exit 1
fi

STAGE="$(mktemp -d)"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

install -d \
  "$STAGE/opt/orbixa" \
  "$STAGE/usr/bin" \
  "$STAGE/usr/share/applications" \
  "$STAGE/usr/share/icons/hicolor/512x512/apps" \
  "$STAGE/usr/share/icons/hicolor/192x192/apps" \
  "$STAGE/usr/share/orbixa" \
  "$STAGE/DEBIAN"

cp -a "$BUNDLE/." "$STAGE/opt/orbixa/"
ln -s /opt/orbixa/orbixa "$STAGE/usr/bin/orbixa"
install -m 0644 "$ROOT/linux/packaging/orbixa.desktop" \
  "$STAGE/usr/share/applications/orbixa.desktop"
install -m 0644 "$ROOT/assets/icons/orbixa-512.png" \
  "$STAGE/usr/share/icons/hicolor/512x512/apps/orbixa.png"
install -m 0644 "$ROOT/assets/icons/orbixa-192.png" \
  "$STAGE/usr/share/icons/hicolor/192x192/apps/orbixa.png"
printf '%s\n' "$APP_VERSION" > "$STAGE/usr/share/orbixa/version"
chmod 0755 "$STAGE/opt/orbixa/orbixa"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: orbixa
Version: ${VERSION}
Section: net
Priority: optional
Architecture: ${ARCH}
Maintainer: Orbixa <orbixa@users.noreply.github.com>
Homepage: https://github.com/Defuuls/Orbixa
Depends: libgtk-3-0 | libgtk-3-0t64, libblkid1, liblzma5, libstdc++6, libc6 (>= 2.35), libmpv2 | libmpv1
Recommends: libva2, libva-drm2, mesa-va-drivers
Description: Read-only imageboard browser and media archiver
 Orbixa for Debian and Ubuntu. It is the same app as the mobile builds,
 with a large desktop window, higher image resolutions, and saving a
 file into a folder you choose.
EOF

mkdir -p "$(dirname "$OUTPUT")"
dpkg-deb --root-owner-group --build "$STAGE" "$OUTPUT"
echo "Built $OUTPUT"
