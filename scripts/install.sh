#!/bin/zsh
# Builds the release version for this Mac and puts it in /Applications.
# With --build-only it stops before installing.
set -euo pipefail
cd "${0:A:h}/.."
build="${TMPDIR:-/tmp}/BoardApp-release"
app="/Applications/Board.app"
id_of() { /usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$1/Contents/Info.plist"; }

xcodebuild -project BoardApp.xcodeproj -scheme BoardApp -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$build" -quiet build
new="$build/Build/Products/Release/BoardApp.app"
[[ "${1:-}" == --build-only ]] && { echo "Built $new"; exit 0; }

id="$(id_of "$new")"
if [[ -e "$app" ]]; then
  # Never replace an app that isn't this one.
  [[ "$(id_of "$app")" == "$id" ]] || { echo "$app is a different app, so nothing was installed." >&2; exit 1; }
  osascript -e "quit app id \"$id\"" || true
  rm -r "$app"
fi
ditto "$new" "$app"
echo "Installed $app"
