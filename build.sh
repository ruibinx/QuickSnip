#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

case "${1:-}" in
    "") universal=false ;;
    --universal) universal=true ;;
    *) echo "Usage: ./build.sh [--universal]" >&2; exit 2 ;;
esac

mkdir -p .build dist
stage="$(mktemp -d "$PWD/.build/bundle.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/轻截.app"
exe="$app/Contents/MacOS/QuickSnip"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/AppIcon.iconset"

if "$universal"; then
    binaries=()
    for arch in arm64 x86_64; do
        swift build -c release --arch "$arch"
        binaries+=("$(swift build -c release --arch "$arch" --show-bin-path)/QuickSnip")
    done
    lipo -create "${binaries[@]}" -output "$exe"
    lipo "$exe" -verify_arch arm64 x86_64
else
    swift build -c release
    cp "$(swift build -c release --show-bin-path)/QuickSnip" "$exe"
fi

swift scripts/Icon.swift "$stage/AppIcon.iconset"
iconutil -c icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --all-architectures "$app"

if "$universal"; then
    version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
    archive="QuickSnip-${version}-macOS-universal.zip"
    ditto -c -k --norsrc --keepParent "$app" "$stage/$archive"
    mv "$stage/$archive" dist/
    (cd dist && shasum -a 256 "$archive" > SHA256SUMS.txt)
    echo "$PWD/dist/$archive"
else
    ditto "$app" "$PWD/dist/轻截.app"
    codesign --verify --strict "$PWD/dist/轻截.app"
    echo "$PWD/dist/轻截.app"
fi
