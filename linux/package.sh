#!/usr/bin/env bash
set -euo pipefail

if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
  echo 'Run this script on x86_64 Linux.' >&2
  exit 1
fi

cd "$(dirname "$0")/.."
release_dir=${FROMSCRATCH_RELEASE_DIR:-release/native}
mkdir -p "$release_dir" linux/build
release_dir=$(cd "$release_dir" && pwd)
work=$(mktemp -d "$release_dir/.flatpak.XXXXXX")
trap 'rm -rf "$work"' EXIT

app_id=eco.schmidt.FromScratch
manifest="linux/$app_id.json"
flatpak-builder --user --install-deps-from=flathub --default-branch=stable \
  --state-dir="$PWD/linux/build/flatpak-state" --repo="$work/repo" "$@" "$work/build" "$manifest"

version=$(flatpak build "$work/build" /app/bin/fromscratch --version)
if [[ ! $version =~ ^FromScratch\ ([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
  printf 'Unexpected version output: %s\n' "$version" >&2
  exit 1
fi
name="FromScratch-${BASH_REMATCH[1]}-x86_64.flatpak"
flatpak build-bundle --arch=x86_64 --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo \
  "$work/repo" "$work/$name" "$app_id" stable
mv -f "$work/$name" "$release_dir/$name"
printf 'Created %s\n' "$release_dir/$name"
