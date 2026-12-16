#!/usr/bin/env bash
set -euo pipefail

if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
  echo 'Run this script on an Apple Silicon Mac.' >&2
  exit 1
fi
if [[ $# -gt 1 || ( $# -eq 1 && ${1:-} != --adhoc ) ]]; then
  echo 'Usage: macos/package.sh [--adhoc]' >&2
  exit 2
fi

adhoc=false
identity=${CSC_NAME:-Alexander Schmidt (46G968G89X)}
identity="Developer ID Application: ${identity#Developer ID Application: }"
notary_profile=${APPLE_KEYCHAIN_PROFILE:-fromscratch}
if [[ $# -eq 1 ]]; then
  adhoc=true
elif ! security find-identity -v -p codesigning | grep -Fq "\"$identity\""; then
  printf 'Developer ID identity unavailable: %s\n' "$identity" >&2
  exit 1
fi

cd "$(dirname "$0")/.."
release_dir=${FROMSCRATCH_RELEASE_DIR:-release/native}
if $adhoc; then
  release_dir="$release_dir/adhoc"
fi
mkdir -p "$release_dir"
release_dir=$(cd "$release_dir" && pwd)
work=$(mktemp -d "$release_dir/.macos.XXXXXX")
trap 'rm -rf "$work"' EXIT

xcodebuild -project macos/FromScratch.xcodeproj -scheme FromScratch -configuration Release \
  -derivedDataPath macos/build CODE_SIGNING_ALLOWED=NO build

image_contents="$work/image"
app="$image_contents/FromScratch.app"
mkdir "$image_contents"
ditto macos/build/Build/Products/Release/FromScratch.app "$app"
ln -s /Applications "$image_contents/Applications"

plist="$app/Contents/Info.plist"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")
build_version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$plist")
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || $version != "$build_version" ]]; then
  echo 'The bundle must use the same X.Y.Z version for both version fields.' >&2
  exit 1
fi
lipo -verify_arch arm64 "$app/Contents/MacOS/FromScratch"

name="FromScratch-$version-arm64"
zip="$work/$name-mac.zip"
dmg="$work/$name.dmg"
if $adhoc; then
  codesign --force --sign - "$app"
else
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
  # Use a ZIP for submission and attach the ticket to the app before building either final package.
  ditto -c -k --sequesterRsrc --keepParent "$app" "$work/notary.zip"
  xcrun notarytool submit "$work/notary.zip" --keychain-profile "$notary_profile" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type exec "$app"
fi
codesign --verify --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
hdiutil create -quiet -volname FromScratch -srcfolder "$image_contents" -fs HFS+ -format UDZO "$dmg"

if ! $adhoc; then
  codesign --timestamp --sign "$identity" "$dmg"
  xcrun notarytool submit "$dmg" --keychain-profile "$notary_profile" --wait
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
  codesign --verify --strict "$dmg"
fi
hdiutil verify -quiet "$dmg"
mv -f "$zip" "$dmg" "$release_dir/"
printf 'Created %s\n' "$release_dir/$name-mac.zip" "$release_dir/$name.dmg"
