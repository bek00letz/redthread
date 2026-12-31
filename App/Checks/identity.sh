#!/bin/bash
# A build for testing must never share settings or unsaved work with the app people use,
# and must never offer to open their books. Asks Xcode what each kind of build would be.
set -euo pipefail
cd "$(dirname "$0")/.."

setting() { # configuration name
  xcodebuild -project App.xcodeproj -target App -configuration "$1" -showBuildSettings 2>/dev/null |
    sed -n "s/^ *$2 = //p"
}
expect() { # what found wanted
  [[ "$2" == "$3" ]] || { echo "$1 is \"$2\", and should be \"$3\"."; exit 1; }
}

people=$(setting Release PRODUCT_BUNDLE_IDENTIFIER)
[[ -n "$people" ]] || { echo "Xcode gave no identifier."; exit 1; }
expect "The identifier people get" "$people" "$(setting Release PRODUCT_IDENTIFIER_PREFIX)"
expect "The identifier for testing" "$(setting Debug PRODUCT_BUNDLE_IDENTIFIER)" "$people.debug"
expect "The helper people get" "$(setting Release ONLINE_HELPER_IDENTIFIER)" "$people.online-models"
expect "The helper for testing" "$(setting Debug ONLINE_HELPER_IDENTIFIER)" "$people.debug.online-models"
expect "What people get, for a book" "$(setting Release PROJECT_HANDLER_RANK)" "Owner"
expect "A build for testing, for a book" "$(setting Debug PROJECT_HANDLER_RANK)" "None"
echo "The app is $people. Builds for testing keep apart from it."
