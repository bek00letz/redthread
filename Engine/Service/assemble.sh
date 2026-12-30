#!/bin/bash
# Builds the test host: a small sandboxed app with the engine's service inside
# it, put together the way the real app will be. Signed for this machine only.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
setting() { sed -n "s/^$1 *= *//p" "$root/Config/Product.xcconfig"; }
prefix=$(setting PRODUCT_IDENTIFIER_PREFIX)
target=$(setting MACOSX_DEPLOYMENT_TARGET)
app="$here/.build/TestHost.app"

"$here/build-library.sh" shipping
"$here/build-library.sh" faults

# Each build has its own folder, so the two libraries can never be mixed up.
build() { # variant product
  ENGINE_VARIANT=$1 swift build --package-path "$here" --scratch-path "$here/.build/$1" \
    --configuration release --product "$2" >&2
  ENGINE_VARIANT=$1 swift build --package-path "$here" --scratch-path "$here/.build/$1" \
    --configuration release --show-bin-path
}
shipping=$(build shipping EngineService)
faults=$(build faults EngineService)
build shipping EngineTestHost > /dev/null

plist() { # file key type value ...
  local file=$1; shift
  plutil -create xml1 "$file"
  while (($#)); do plutil -insert "$1" "-$2" "$3" "$file"; shift 3; done
}

service() { # name binary [codesign options]
  local id=$prefix.$1 binary=$2; shift 2
  local bundle=$app/Contents/XPCServices/$id.xpc
  mkdir -p "$bundle/Contents/MacOS"
  cp "$binary" "$bundle/Contents/MacOS/EngineService"
  plist "$bundle/Contents/Info.plist" \
    CFBundleIdentifier string "$id" CFBundleName string EngineService \
    CFBundleExecutable string EngineService CFBundlePackageType string 'XPC!' \
    CFBundleShortVersionString string 1.0 CFBundleVersion string 1 \
    LSMinimumSystemVersion string "$target" \
    XPCService json '{"ServiceType":"Application"}'
  codesign --force --sign - --options runtime "$@" "$bundle"
}

sandboxed=(--entitlements "$here/Support/Sandboxed.entitlements")
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
service engine "$shipping/EngineService" "${sandboxed[@]}"
service engine-faults "$faults/EngineService" "${sandboxed[@]}"
service engine-unconfined "$faults/EngineService"

cp "$shipping/EngineTestHost" "$app/Contents/MacOS/EngineTestHost"
cp "$root/Engine/Fixtures/pride-and-prejudice.txt" "$root/Engine/Fixtures/names/two-alphabets.txt" \
  "$app/Contents/Resources/"
plist "$app/Contents/Info.plist" \
  CFBundleIdentifier string "$prefix.engine-test-host" CFBundleName string EngineTestHost \
  CFBundleExecutable string EngineTestHost CFBundlePackageType string APPL \
  CFBundleShortVersionString string 1.0 CFBundleVersion string 1 \
  LSMinimumSystemVersion string "$target" LSUIElement bool YES \
  EngineServiceName string "$prefix.engine" \
  FaultServiceName string "$prefix.engine-faults" \
  UnconfinedServiceName string "$prefix.engine-unconfined"
codesign --force --sign - --options runtime "${sandboxed[@]}" "$app"
codesign --verify --deep --strict "$app"
echo "$app"
