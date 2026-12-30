#!/bin/bash
# Checks two promises about the library an app embeds: everything linked into
# it is credited in THIRD-PARTY-NOTICES.md, and none of it is networking code.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
notices=$root/THIRD-PARTY-NOTICES.md
cd "$root/Engine/draftline/wails"
export CGO_ENABLED=1 GOOS=${1:-$(go env GOOS)}

failed=0
modules=$(go list -deps -f '{{with .Module}}{{if .Version}}{{.Path}} {{.Version}}{{end}}{{end}}' ./bridge | sort -u)
echo "Linked modules:"
while read -r path version; do
  if grep -qF "\`$path\` $version" "$notices"; then
    echo "  $path $version"
  else
    echo "  $path $version is not credited in THIRD-PARTY-NOTICES.md" >&2
    failed=1
  fi
done <<< "$modules"

if network=$(go list -deps ./bridge | grep -E '^(net|net/.*|crypto/tls)$'); then
  echo "Networking code is linked: $network" >&2
  failed=1
else
  echo "No networking code is linked."
fi
exit $failed
