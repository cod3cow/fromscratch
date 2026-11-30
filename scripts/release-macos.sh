#!/usr/bin/env bash
# Builds, signs and notarizes the macOS package locally and uploads it to the GitHub release for the
# current package.json version (replacing the ad-hoc signed files the Release workflow put there).
#
# Requirements (macOS only):
#   - "Developer ID Application" certificate in the login keychain
#   - notarytool keychain profile:  xcrun notarytool store-credentials "fromscratch" --apple-id … --team-id …
#   - gh CLI, authenticated
#
# Usage:  CSC_NAME="Your Name (TEAMID)" npm run release-macos
set -euo pipefail

if [[ "$(uname)" != "Darwin" ]]; then
  echo "release-macos only works on macOS." >&2
  exit 1
fi
: "${CSC_NAME:?Set CSC_NAME to your signing identity, e.g. CSC_NAME=\"Your Name (TEAMID)\"}"
export CSC_NAME
export APPLE_KEYCHAIN_PROFILE="${APPLE_KEYCHAIN_PROFILE:-fromscratch}"

cd "$(dirname "$0")/.."
version="$(node -p "require('./package.json').version")"
tag="v${version}"
repo="$(node -p "require('./package.json').repository.url.replace(/^https:\/\/github.com\//, '').replace(/\/$/, '')")"

gh release view "$tag" --repo "$repo" >/dev/null || {
  echo "Release $tag does not exist in $repo yet. Push the tag first so the Release workflow creates the draft." >&2
  exit 1
}

npm run package-macos

for app in release/mac-arm64/FromScratch.app; do
  spctl -a -t exec "$app" || { echo "Gatekeeper rejected $app – not notarized?" >&2; exit 1; }
  xcrun stapler validate "$app"
done

gh release upload "$tag" release/FromScratch-"${version}"-arm64.dmg release/FromScratch-"${version}"-arm64-mac.zip \
  --repo "$repo" --clobber
echo "Uploaded notarized macOS build to $tag. Review and publish the release on GitHub."
