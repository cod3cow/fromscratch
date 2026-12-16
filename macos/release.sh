#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || ! ${1:-} =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo 'Usage: macos/release.sh vX.Y.Z' >&2
  exit 2
fi

cd "$(dirname "$0")/.."
tag=$1
repo=cod3cow/fromscratch
version=${tag#v}

if ! git diff --quiet HEAD -- macos shared resources/icon.icns LICENSE; then
  echo 'Commit the changes to the macOS package inputs before releasing.' >&2
  exit 1
fi
if [[ $(gh api "repos/$repo/commits/$tag" --jq .sha) != "$(git rev-parse HEAD)" ]]; then
  printf 'Check out the commit tagged %s on GitHub.\n' "$tag" >&2
  exit 1
fi
if [[ $(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft) != true ]]; then
  printf 'Wait for the Native Release workflow to create a draft for %s.\n' "$tag" >&2
  exit 1
fi

output=$(mktemp -d)
trap 'rm -rf "$output"' EXIT
FROMSCRATCH_RELEASE_DIR="$output" macos/package.sh
name="FromScratch-$version-arm64"
dmg="$output/$name.dmg"
zip="$output/$name-mac.zip"
if [[ ! -s "$dmg" || ! -s "$zip" ]]; then
  printf 'The DMG and ZIP versions must match the tag %s.\n' "$tag" >&2
  exit 1
fi

gh release upload "$tag" "$dmg" "$zip" --repo "$repo" --clobber
printf 'Uploaded the notarized macOS packages to the draft for %s.\n' "$tag"
