#!/bin/zsh
# Builds the Mac and iPhone/iPad versions and sends them to TestFlight.
# Needs Config/Local.xcconfig, Xcode signed in to that team, and an app in App Store Connect with the same bundle id.
# With --build-only it makes both archives without signing, and sends nothing.
set -euo pipefail
cd "${0:A:h}/.."
out="${TMPDIR:-/tmp}/Board-testflight"
rm -rf "$out"; mkdir -p "$out"
build=$(date -u +%Y%m%d.%H%M)

signing=(-allowProvisioningUpdates)
[[ "${1:-}" == --build-only ]] && signing=(CODE_SIGNING_ALLOWED=NO)

archive() {
  xcodebuild archive -project BoardApp.xcodeproj -scheme BoardApp -destination "generic/platform=$1" \
    -archivePath "$out/$1" -derivedDataPath "$out/build-$1" -quiet CURRENT_PROJECT_VERSION="$build" $signing
  echo "Built $1 $build"
}
archive macOS & mac=$!
archive iOS & ios=$!
wait $mac; wait $ios
[[ "${1:-}" == --build-only ]] && { echo "Nothing was sent."; exit 0; }

cat > "$out/options.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
</dict></plist>
P
for platform in macOS iOS; do
  xcodebuild -exportArchive -archivePath "$out/$platform.xcarchive" -exportPath "$out/export-$platform" \
    -exportOptionsPlist "$out/options.plist" -allowProvisioningUpdates
  echo "Sent $platform $build"
done
