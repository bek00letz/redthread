#!/bin/bash
# Checks that Engine/draftline is exactly the upstream commit it claims to be,
# apart from the one folder of ours inside it.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
source=https://github.com/DraftlineStudio/draftlinestudio
commit=$(tr -d '[:space:]' < "$root/Engine/draftline/wails/bridge/core/upstream-revision.txt")

git -C "$root" fetch --quiet --depth 1 --no-tags "$source" "$commit"
if git -C "$root" diff --exit-code --stat "$commit^{tree}" HEAD:Engine/draftline -- . ':(exclude)wails/bridge'; then
  echo "The engine matches upstream ${commit:0:7}."
else
  echo "The files above differ from upstream ${commit:0:7}. Changes belong in wails/bridge, or upstream." >&2
  exit 1
fi
