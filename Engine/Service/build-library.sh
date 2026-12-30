#!/bin/bash
# Builds the engine as a static library Swift can import.
#
#   build-library.sh shipping   the library an app embeds
#   build-library.sh faults     the same, plus operations that fail on purpose
set -euo pipefail

variant=${1:-shipping}
case $variant in
  shipping) tags="" ;;
  faults) tags="faultinjection" ;;
  *) echo "Choose shipping or faults." >&2; exit 64 ;;
esac

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
bridge=$root/Engine/draftline/wails/bridge
out=$here/Artifacts/$variant

target=$(sed -n 's/^MACOSX_DEPLOYMENT_TARGET *= *//p' "$root/Config/Product.xcconfig")
export MACOSX_DEPLOYMENT_TARGET=$target CGO_ENABLED=1 GOOS=darwin GOARCH=arm64

rm -rf "$out"
mkdir -p "$out"
# -trimpath keeps this machine's folder names out of the library.
(cd "$bridge" && go build -trimpath -tags "$tags" -buildmode=c-archive -o "$out/libengine.a" .)
xcodebuild -create-xcframework -library "$out/libengine.a" -headers "$bridge/include" \
  -output "$out/EngineLibrary.xcframework"
rm "$out/libengine.a" "$out/libengine.h"
