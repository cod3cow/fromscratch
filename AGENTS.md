# FromScratch developer notes

FromScratch 2 is a native autosaving scratchpad for macOS 13+ on Apple Silicon and x86_64 Linux.
The macOS app uses Swift and AppKit. The Linux app uses Vala, GTK4, libadwaita and GtkSourceView 5.
The shared application identifier is `eco.schmidt.FromScratch`. These are the supported platforms.

Alexander Schmidt <alexander@schmidt.eco> maintains `cod3cow/fromscratch`. Kilian Valkhof created the
original FromScratch.
The `v1.6.0` tag contains the last Electron-based version and its release tooling.
Use `shared/SPEC.md` as the source of truth for editor behaviour and 1.x compatibility.

## Layout

```
macos/FromScratch/                  Swift/AppKit app and localized strings
macos/Tests/                        XCTest and a portable launch test
macos/package.sh                    Local DMG and ZIP build, signing and notarization
macos/release.sh                    Build and upload notarized macOS assets to a draft
linux/src/                          Vala/GTK app
linux/data/                         Desktop and AppStream metadata
linux/po/                           gettext translations
linux/eco.schmidt.FromScratch.json  GNOME 50 Flatpak manifest
linux/package.sh                    Flatpak build and bundle
linux/tests/                        GLib tests, X11 and installed Flatpak smoke tests
shared/fixtures/                    1.x data directories and shared logic test cases
shared/fonts/                       Fira Code Regular and Retina with the OFL
shared/{en,de}.lproj/               Shared localized welcome notes
.github/workflows/native-ci.yml     Native checks on pull requests and default-branch pushes
.github/workflows/flatpak.yml       Reusable x86_64 Flatpak build and smoke test
.github/workflows/release.yml       Tagged Flatpak build and draft GitHub release
```

## Build and test

On macOS install Xcode. Build, test and launch with a temporary profile from the repository root.

```sh
xcodebuild -project macos/FromScratch.xcodeproj -scheme FromScratch -derivedDataPath macos/build test
swift macos/Tests/portable-smoke.swift macos/build/Build/Products/Debug/FromScratch.app/Contents/MacOS/FromScratch
macos/build/Build/Products/Debug/FromScratch.app/Contents/MacOS/FromScratch --portable /tmp/fromscratch-macos
```

On Linux install Meson 1.3+, a C compiler, Vala, gettext, GTK 4.14+, libadwaita 1.6+, GtkSourceView 5,
JSON-GLib, Fontconfig and PangoCairo development packages. Add `gtk4-x11` and `x11` for X11 window
positioning. The smoke test also needs Python 3, Xvfb, xdotool and D-Bus.

```sh
meson setup linux/build linux
meson compile -C linux/build
meson test -C linux/build --print-errorlogs
dbus-run-session -- xvfb-run -a python3 linux/tests/smoke-test.py linux/build/fromscratch
linux/build/fromscratch --portable /tmp/fromscratch-linux
```

Debug builds default to `~/.fromscratch/dev`. Xcode Release and Meson `--buildtype=release` use
`~/.fromscratch`. Use separate portable directories for tests or when running alongside 1.x.

The GitHub Linux job builds with the GNOME SDK and runs the Meson tests. It installs the resulting
bundle, opens a copied 1.6 fixture and verifies that it saves under X11. The Apple Silicon job runs
XCTest and the portable launch test. A headless Sway test with XWayland disabled also verified
fullscreen, Find dismissal and saving a 1.6 fixture. That Wayland test ran in Docker with x86_64
emulation on ARM and its Seccomp filter disabled.

## Data and platform details

- **Data compatibility.** The note is `content.txt` in `~/.fromscratch`. Settings are individual JSON
  files in the 1.x node-localstorage format. Both apps read and write `folds`, `fontSize`,
  `windowstate`, `theme` and `lightTheme`. macOS also handles `hideUpdateMessage`. A missing
  `theme` with legacy `lightTheme: true` selects light mode. Continue writing the resolved
  `lightTheme` for older versions.
- **Autosave and locking.** Each data directory has its own advisory lock. Text and folds are written
  in that order through the same background queue. Edits debounce for 300 ms and flush on close,
  quit or loss of focus. An edit is required before a fresh profile writes the welcome note.
- **Folding.** AppKit uses TextKit 1 null glyphs and keeps the full text storage for native Copy and
  Find. GTK hides child lines when a following line exists and explicitly includes invisible text in
  Copy, Cut and autosave. Fold positions use the 1.x CR/LF line boundaries and UTF-16 offsets.
  The original probes are in `prototype/folding:shared/folding-prototype.md`.
- **Search.** macOS uses the native find bar. Linux searches an untagged buffer and maps selections
  by character offset. Replace All uses 1.x's `$0` through `$9` substitution syntax and replays
  changes as a single undo group, preserving folds outside the replaced ranges.
- **Appearance and language.** AppKit follows `NSApp.appearance` and uses under-window vibrancy.
  Increase Contrast or Reduce Transparency selects an opaque editor background. GTK follows
  Adwaita and the system accent. Both register their bundled Fira Code privately. AppKit compiles
  `Localizable.xcstrings`. Meson installs the Linux gettext catalog under `localedir`. Both apps
  select the welcome note and UI strings using the system language.
- **Window state.** Geometry writes debounce for 250 ms and preserve normal bounds in fullscreen
  and maximized mode. AppKit converts 1.x's top-left coordinates. X11 can restore and sample
  positions. Wayland preserves the saved x/y values and uses GTK's restorable size. The Wayland
  app ID matches the desktop filename. `StartupWMClass=fromscratch` matches the X11 window.
- **Updates.** macOS queries the latest published GitHub release five seconds after launch and
  on demand. The banner opens the specific release. Dismissal persists its version. Linux updates
  are managed by the package manager.

## Packaging

`macos/package.sh` builds a Developer ID signed, notarized arm64 DMG and ZIP in `release/native/`.
`macos/package.sh --adhoc` builds local test packages in `release/native/adhoc/`. The ZIP contains
the stapled app. The DMG is signed and stapled separately.

On x86_64 Linux, install Flatpak and flatpak-builder. Run these commands from the repository root.

```sh
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
linux/package.sh
flatpak install --user release/native/FromScratch-2.0.0-x86_64.flatpak
```

The manifest packages both languages and uses Wayland with X11 fallback, IPC for X11 and
`~/.fromscratch:create` for compatible data. It has no network permission. Meson installs the
desktop entry, AppStream metadata, app icon and licenses. `FROMSCRATCH_RELEASE_DIR` overrides
the output directory for local package builds.

## Release

1. Set the same version in the Mac project's `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`,
   the Linux Meson project and the AppStream release entry. Set the AppStream release date and
   merge the tested release commit.
2. From that commit, create and push a signed annotated tag such as `v2.0.0`.

   ```sh
   git tag -s v2.0.0 -m "FromScratch 2.0.0"
   git push origin refs/tags/v2.0.0
   ```

3. **Native Release** builds and tests the tagged Flatpak on x86_64. It creates a GitHub draft
   only when the packaged version matches the tag. This job uses the same Flatpak workflow
   as Native CI.
4. On an Apple Silicon Mac with the Developer ID identity, notarytool profile and authenticated
   GitHub CLI, check out the tagged commit and run `macos/release.sh v2.0.0`. The script verifies
   the tag on GitHub, builds fresh notarized assets and uploads them to the draft.
5. Review the release notes and the three assets on GitHub. Publish the draft after review.

### Developer ID and notarization

The default signing identity is `Alexander Schmidt (46G968G89X)`. Set `CSC_NAME` to select
another Developer ID Application identity. The native app uses hardened runtime. The login
keychain profile defaults to `fromscratch`. Set `APPLE_KEYCHAIN_PROFILE` to override it. Leave
`APPLE_KEYCHAIN` unset so notarytool searches its default keychain.

Use `security find-identity -v -p codesigning` to check the identity. Apple’s Developer ID G2
intermediate certificate may be needed before macOS recognises it. If a keychain prompt timed out,
run `xcrun notarytool history --keychain-profile fromscratch` in the foreground and allow access.

Verify the app with `spctl --assess --type exec -vv FromScratch.app` and
`xcrun stapler validate FromScratch.app`. Verify the DMG with `xcrun stapler validate` as well.
macOS 27 deprecates `hdiutil` image commands. The local package script uses them while available.
