# FromScratch – notes for developers and coding agents

This file is the hand-over document for this fork. It records the current state, the decisions behind
it and the non-obvious pitfalls, so work can continue on any machine (macOS or Linux) without prior
context. Keep it up to date when something here changes.

## What this is

FromScratch is a tiny autosaving scratchpad (Electron + React + CodeMirror 5). This repository is a fork
of [kilian/fromscratch](https://github.com/kilian/fromscratch) (last upstream release 1.4.3, 2019),
modernized in 2026 to run on current and future macOS versions and on Linux.

- Repository: `cod3cow/fromscratch` (git remote `origin`; `upstream` points to kilian/fromscratch, kept
  only for reference). Detaching the GitHub fork relation was requested on 2026-12-14 (pending);
  upstream is inactive since 2019. Maintainer: Alexander Schmidt <alexander@schmidt.eco> (package.json `author`, deb
  `maintainer`); Kilian Valkhof stays credited as `contributors`, in LICENSE and in the README.
- Bundle identifier: `eco.schmidt.FromScratch`
- Supported: macOS 13+ (Electron 45 minimum, `LSMinimumSystemVersion 13.0`) on **Apple Silicon
  only**, 64-bit Linux (x86_64). **Windows is not supported** and should not be re-added.

## Layout

```
src/main/index.js        Electron main process: window, menu, shortcuts, storage, IPC, update check
src/preload/index.js     contextBridge API exposed to the renderer as window.fromscratch
src/renderer/            React UI (index.jsx, components/), Sass styles, index.html
shared/fonts/            Fira Code Regular and Retina plus the SIL Open Font License
scripts/build.mjs        esbuild bundler (main, preload, renderer + Sass plugin) -> dist/
scripts/smoke-test.mjs   launches the built app with a throwaway data dir, waits for the editor
scripts/release-macos.sh local signed + notarized macOS build, uploaded to the GitHub release
electron-builder.config.cjs  packaging (dmg/zip arm64, AppImage/deb), signing logic
build/entitlements.mac.plist hardened-runtime entitlements (allow-jit)
.github/workflows/ci.yml      lint + smoke test + packaging on macOS and Ubuntu for PRs/master
.github/workflows/release.yml tag v1.*.* -> build Electron for both platforms -> draft GitHub release
.github/dependabot.yml   monthly grouped npm + Actions updates (CodeMirror/ESLint majors ignored)
```

## Commands

```sh
npm ci                     # install (Node >= 22.12, Node 26 LTS recommended; CI uses 26)
npm start                  # build + run
npm run dev                # watch build, auto-reload, devtools, data in ~/.fromscratch/dev
npm run lint               # ESLint 9 flat config + prettier --check (npm run format to fix)
npm run smoke-test         # build + launch real app headless-ish; headless Linux: xvfb-run -a npm run smoke-test
npm run package-linux      # release/*.AppImage, *.deb   (works on Linux and macOS)
npm run package-macos      # release/*.dmg, *.zip        (macOS only)
npm run release-macos      # macOS only: notarized build -> upload to existing GitHub release
```

`FROMSCRATCH_SMOKE_SCREENSHOT=/path/out.png` makes the smoke test save a screenshot (best effort; it
fails silently on GPU-less machines). On macOS the screenshot shows only the web layer, not the
vibrancy behind it.

## Architecture decisions (and why)

- **esbuild + Dart Sass instead of webpack/Babel 6/node-sass.** The 2019 toolchain no longer builds with
  current Node. Everything (including React, CodeMirror, node-localstorage) is bundled, so all npm
  packages are devDependencies and the packaged app.asar is < 1 MB.
- **Security model:** `contextIsolation: true`, `sandbox: true`, `nodeIntegration: false`. The renderer
  only talks to main via the small API in `src/preload/index.js`; main validates the sender and the
  allowed storage keys. CSP in `src/renderer/index.html`. Do not reintroduce `remote` or node access in
  the renderer.
- **Shortcuts** are handled in main via `webContents.on('before-input-event')` (`handleShortcut`), not
  `globalShortcut` (which grabbed keys system-wide in the old version). `preventDefault()` there also
  suppresses the duplicate menu accelerator. Menu accelerators are display-only for these actions.
  Editor-level keys (fold, checkbox, search, swap lines) live in CodeMirror `extraKeys` in
  `FromScratch.jsx`.
- **macOS window:** `titleBarStyle: 'hidden'`, `vibrancy: 'under-window'`, transparent background.
  Light/dark is applied via `nativeTheme.themeSource` (drives vibrancy material and traffic lights);
  the renderer follows via `prefers-color-scheme` (no JS involved).
- **Theming:** main owns the theme (`theme`: `system` | `light` | `dark`, default `system`) and sets
  `nativeTheme.themeSource`; Cmd/Ctrl+I flips the shown appearance and lands on `system` when that
  matches the OS. Colours are CSS custom properties in `styles/_variables.scss` (neutral light + dark
  set modelled on the macOS label colour / libadwaita, derived tones via `color-mix`, translucent so
  they work over vibrancy). The system accent colour
  (macOS `systemPreferences.getAccentColor()`, Linux XDG portal `org.freedesktop.appearance
  accent-color` via `gdbus`, re-read on window focus) is sent to the renderer and set as `--accent`
  (cursor, selection, search). Terminal colour schemes were considered and rejected: they belong to
  each terminal app, there is no system API for them.
- **Text inset:** `--text-inset` (20px, same as the macOS widget margin and `trafficLightPosition`
  {20, 20}, so the close button sits above the text start) is shared by lines, fold gutter and
  search bar. The line padding rule needs `pre.CodeMirror-line` to beat CodeMirror's own
  `padding: 0 4px`.
- **Linux window association:** `desktopName: fromscratch.desktop` in package.json plus
  `linux.syncDesktopName` make the window's WM_CLASS / Wayland app_id, the installed .desktop file
  name and `StartupWMClass` all `fromscratch` (verified with xprop under Xvfb). Before that,
  `StartupWMClass=FromScratch` never matched the real WM_CLASS. Don't rename either without the other.
- **Linux window:** normal frame. `titleBarStyle: 'hidden'` must stay macOS-only – on Linux it creates
  a frameless, unmovable window.
- **Data compatibility:** notes in `~/.fromscratch/content.txt`, settings as node-localstorage
  `JSONStorage` files next to it (`fontSize`, `lightTheme`, `folds`, `windowstate`,
  `hideUpdateMessage`), identical to upstream 1.4.3 – keep it that way. Added since: `theme`; without
  it, `lightTheme: true` maps to `light`, anything else to `system`. `lightTheme` is still written
  (resolved appearance) for older versions. `--portable [dir]` still works.
- **Single instance per data location:** `requestSingleInstanceLock()` is scoped to the `userData`
  directory, so it is taken *after* `getDataLocation()`. Portable instances and `npm run dev`
  (userData `FromScratch-dev`) therefore run next to an installed FromScratch, and the smoke test works
  while the installed app is open.
- **CodeMirror 5** is kept (maintenance mode, stable). Migrating to CodeMirror 6 would be a rewrite of
  folding, search UI and key handling – a separate project.
- **CSS order matters:** CodeMirror CSS is imported in `index.jsx` before `app.scss`; the editor theme
  is loaded *last* via `meta.load-css("cm-theme")` at the end of `app.scss`.
- **Update check** (`checkForUpdates` in main): GitHub API `releases/latest` of `cod3cow/fromscratch`,
  tag format `vX.Y.Z`. Drafts and prereleases are ignored, so only *published* releases trigger the
  in-app banner. Clicking it opens the latest release page.

## Releasing

1. Bump the version: `npm version patch --no-git-tag-version` (or minor/major), commit.
2. Tag and push: `git tag -s vX.Y.Z -m "FromScratch X.Y.Z" && git push origin master --follow-tags`.
   The tag must be annotated: `--follow-tags` skips lightweight tags, and with `tag.gpgsign = true`
   (as on the maintainer's Mac) a plain `git tag vX.Y.Z` fails with "no tag message?". Use `-a`
   instead of `-s` where no signing key is set up.
3. `release.yml` verifies tag == package.json version, runs lint + smoke tests, builds both
   platforms and creates a **draft** release with all files. If the macOS job fails or never gets a
   runner (GitHub's Apple Silicon runners had capacity problems on 2026-11-30: jobs were cancelled
   after 15 min with "not acquired by Runner"), the draft is still created with the Linux files and a
   warning; add the macOS files with `npm run release-macos` on a Mac.
4. **macOS build – the standard path is local:** on the Mac, run `npm run release-macos`. It builds,
   signs (default identity `Alexander Schmidt (46G968G89X)`, override with `CSC_NAME`), notarizes via
   the `fromscratch` keychain profile, verifies with Gatekeeper, uploads DMG + ZIP to the draft and
   removes the "macOS build missing" warning from the notes. It adds `--use-system-ca` to
   `NODE_OPTIONS` itself (corporate TLS proxy) and strips a `Developer ID Application: ` prefix from
   `CSC_NAME` (electron-builder rejects it). Takes ~5 min, notarization included.
   CI signing/notarization (release.yml only – ci.yml always builds ad-hoc) uses the secrets
   `MAC_CERTIFICATE_P12_BASE64`, `MAC_CERTIFICATE_PASSWORD`, `APPLE_ID`, `APPLE_APP_SPECIFIC_PASSWORD`,
   `APPLE_TEAM_ID`. All five are set and **signing works in CI**, but notarization fails with
   `HTTP 401 Invalid credentials` (seen with v1.6.0, 2026-12-14): the app-specific password is no
   longer valid. Fixing it was deliberately skipped, so the macOS release job is expected to fail
   until a new app-specific password is stored (test it first with `xcrun notarytool history
   --apple-id … --team-id 46G968G89X --password …`, then `gh secret set APPLE_APP_SPECIFIC_PASSWORD`).
5. Review the draft on GitHub and publish it.

From Linux you can do steps 1–3 and 5; step 4 (notarized macOS build) needs a Mac, or valid CI
secrets – then the release workflow signs and notarizes on the GitHub macOS runner and a release can
be done entirely from Linux. The secrets can be set from any machine with
`gh secret set <NAME> --repo cod3cow/fromscratch`; only exporting the certificate (.p12, including its
private key) has to happen where the key lives – it was created in the login keychain of the Mac used in
2026-11. If that key is lost, create a new Developer ID certificate (a CSR can also be made with
`openssl` on Linux) and update `MAC_CERTIFICATE_P12_BASE64`/`MAC_CERTIFICATE_PASSWORD`.

## macOS signing & notarization – what we learned

- Developer ID team: `46G968G89X` (individual membership; public value, embedded in every signed app).
- `electron-builder.config.cjs`: with `CSC_LINK` or `CSC_NAME` set → Developer ID signing + hardened
  runtime; otherwise ad-hoc signing (`identity: '-'`, hardened runtime off). electron-builder has **no**
  automatic ad-hoc fallback; an unsigned arm64 app is reported as "damaged" by macOS.
- Notarization runs automatically when credentials are present. Locally we use a notarytool keychain
  profile named `fromscratch` → set only `APPLE_KEYCHAIN_PROFILE=fromscratch`. **Do not set
  `APPLE_KEYCHAIN`**: pointing it at `login.keychain-db` makes notarytool fail with "No Keychain password
  item found", because `store-credentials` saves to the default location.
- If notarytool suddenly cannot find the profile, a keychain access prompt probably timed out; run
  `xcrun notarytool history --keychain-profile fromscratch` in the foreground and click "Always Allow".
- A freshly created Developer ID certificate may show up but not be a *valid* identity
  (`security find-identity -v -p codesigning` empty) until Apple's intermediate
  "Developer ID Certification Authority G2" is in the keychain
  (https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer).
- Verify a build: `spctl -a -vvv -t exec release/mac-arm64/FromScratch.app` →
  `accepted, source=Notarized Developer ID`; `xcrun stapler validate …`.
- Only the Account Holder can create Developer ID certificates; a new Program License Agreement must be
  accepted before Apple allows it.

## Environment pitfalls

- **npm ≥ 11 install-script approval:** `package.json` → `allowScripts` allows `esbuild` and denies
  `electron-winstaller` / `@parcel/watcher` (not needed). Electron itself downloads its binary lazily on
  first use (`node_modules/electron/install.js`).
- **TLS-inspecting corporate proxies:** Node does not use the OS certificate store by default, so the
  Electron/electron-builder downloads fail with `SELF_SIGNED_CERT_IN_CHAIN`. Use
  `NODE_OPTIONS=--use-system-ca` (or `NODE_EXTRA_CA_CERTS=/path/ca.pem`). Never disable TLS checks.
- **Linux runtime libraries** (Debian/Ubuntu, if missing): `libgtk-3-0 libnss3 libasound2 libgbm1
  libxss1 libxtst6` (on Ubuntu 24.04+ `libasound2t64`); `xvfb` for headless smoke tests.
- **Ubuntu 23.10+ / AppArmor:** running Electron from `node_modules` may abort with "The SUID sandbox
  helper binary was found, but is not configured correctly". Fix for development:
  `sudo chown root:root node_modules/electron/dist/chrome-sandbox && sudo chmod 4755 node_modules/electron/dist/chrome-sandbox`.
  (Installed .deb packages handle this themselves.) Not yet verified on a real desktop.
- **Linux in Docker** (as used for testing): pass `--no-sandbox` when running as root; D-Bus errors in
  the log are harmless.
- **GitHub macOS runners** occasionally never get assigned; the job then shows as *cancelled* with no
  steps or logs. Just re-run it (`gh run rerun <id> --failed`).
- `npm audit` reports `tar`, `glob` and `minimatch` advisories inside electron-builder (latest 26.18
  as of 2026-12) – build tooling only, not shipped in the app. `npm audit fix --force` would downgrade
  electron-builder; don't.
- **ESLint 10** is out but `eslint-plugin-react` 7.37 only declares support up to ESLint 9; stay on 9
  until it does. Prettier formats code only – Markdown is hand-wrapped and listed in `.prettierignore`.

## 2.0: native rewrite (in progress, branch `native`)

Decided 2026-12-15: FromScratch 2.0 replaces Electron with two native apps, built in parallel –
macOS in Swift/AppKit (`macos/`), Linux in Vala with GTK4, libadwaita and GtkSourceView 5
(`linux/`, Flatpak first), no third-party libraries. Reason: Electron is ~99 % of the 258 MB app and
of the ~420 MB RAM it uses.

- `shared/SPEC.md` is the single source of truth for both apps (all decisions approved 2026-12-15).
- `shared/fixtures/`: data directories in the 1.x format and `cases.json` with logic test cases that
  both native test suites use. `node shared/fixtures/verify-against-1x.mjs` checks the cases against
  the 1.6.0 code (needs this Electron tree; remove it together with the Electron sources).
- The Electron sources stay on `master` until both native apps reach feature parity.

The first milestone has a native scratchpad on each platform. Both load 1.x `content.txt`, debounce
edits for 300 ms, save atomically on a background thread and flush on close, quit or loss of focus.
Missing content shows the shared English welcome text, which is saved only after an edit. Both
editors restore and save indentation folds and can
reveal folded search matches. macOS uses the native find bar. Linux supports plain-text and regex
search with all matches highlighted, scrollbar marks, confirmation for individual replacements and
Replace All. Regex replacement uses 1.x's `$0` through `$9` syntax. Replace All is one undo step.
Both editors use Ctrl+G for Go to Line, including absolute, relative and percentage destinations
and UTF-16 columns.

In the note editor, Cmd (macOS) or Ctrl (Linux) with L or / toggles checkboxes, Up or Down moves
lines, and D deletes lines. Checkbox and line commands are single undo steps and include selected
folded text. Enter copies indentation. Tab inserts a tab or indents selected lines, while Shift+Tab
unindents by one four-column stop. macOS uses Cmd+Home/End for document navigation.

Both editors read and write the 1.x `fontSize`, `windowstate`, `theme` and `lightTheme` files. The
font controls use Cmd/Ctrl+=, +, − and 0. Cmd/Ctrl+I toggles the displayed appearance, and View →
Appearance picks System, Light or Dark. Fira Code Retina on macOS and Regular on Linux are
registered for the app process. Window writes have a 250 ms debounce and keep normal bounds when
maximized or fullscreen. AppKit converts Electron's top-left coordinates. Linux restores
positions through X11 when available, sampling position every 200 ms. Wayland keeps the saved
x/y values and uses GTK's restorable window size, without compositor decoration extents.

The editor uses the neutral light and dark palette, a band for the active line, and a
system-accent caret. Both platforms use 20 px horizontal insets and scale vertical insets with
the font. AppKit keeps the unified title-bar area clear, including at low zoom, and uses
under-window vibrancy with a 35% tint. Increase Contrast or Reduce Transparency selects an opaque
background. GTK uses a flat Adwaita header and an opaque note background.

Both apps toggle native fullscreen with F11 and leave it with Escape after closing the active
search or dialog. macOS also uses Ctrl+Cmd+F. Cmd/Ctrl+S flushes autosave and shows a one-second
confirmation at the bottom centre once the note is saved. F1 toggles the shortcut overview.
On macOS it opens as a Help menu sheet, and Linux uses the GTK shortcuts window with Ctrl+? as
an additional shortcut.

The macOS application menu has the standard About panel, project and support links, and Check
for Updates. It queries GitHub's latest published release five seconds after launch or on demand.
The banner links to the specific release, and dismissing it saves 1.x-compatible `hideUpdateMessage`
JSON through autosave. The manual check still reports an available release whose banner was dismissed.
Linux has a native About dialog with the project website, issue tracker and credits. Updates on
Linux are managed by the package manager.

Both apps follow the system language and offer English and German. macOS builds
`Localizable.xcstrings` into the app bundle. Meson installs Linux's gettext catalog under
`localedir`. Both bundle the same localized welcome notes from `shared/{en,de}.lproj/` and use
them for a new note. Existing note text is loaded verbatim.

Run from the repository root:

```sh
xcodebuild -project macos/FromScratch.xcodeproj -scheme FromScratch -derivedDataPath macos/build test
swift macos/Tests/portable-smoke.swift macos/build/Build/Products/Debug/FromScratch.app/Contents/MacOS/FromScratch
macos/build/Build/Products/Debug/FromScratch.app/Contents/MacOS/FromScratch --portable /tmp/fromscratch-macos

meson setup linux/build linux
meson compile -C linux/build
meson test -C linux/build --print-errorlogs
dbus-run-session -- xvfb-run -a python3 linux/tests/smoke-test.py linux/build/fromscratch
linux/build/fromscratch --portable /tmp/fromscratch-linux
```

Debug builds use `~/.fromscratch/dev` by default. Xcode Release and Meson `--buildtype=release`
use `~/.fromscratch`. Use separate portable directories when testing side by side with 1.x.
The Linux build also needs gettext, JSON-GLib, Fontconfig and PangoCairo. X11 positioning is enabled when
`gtk4-x11` and `x11` are available at build time. The Linux smoke test needs Python 3, Xvfb,
xdotool and a D-Bus session.

Native distribution packages are staged in `release/native/`. `macos/package.sh` builds the
Apple Silicon Release app, signs it with Developer ID and the hardened runtime, and notarizes the
app and DMG with the `fromscratch` keychain profile. The ZIP contains the stapled app. Use `CSC_NAME`
or `APPLE_KEYCHAIN_PROFILE` for another identity or profile. `macos/package.sh --adhoc` creates
local test packages in `release/native/adhoc/`.

On x86_64 Linux with Flatpak and `flatpak-builder`, configure the Flathub user remote and run the
package script from the repository root:

```sh
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
linux/package.sh
flatpak install --user release/native/FromScratch-2.0.0-x86_64.flatpak
```

The manifest uses the GNOME 50 runtime, Wayland with X11 fallback and access to
`~/.fromscratch:create`. The app sandbox has no network permission. The bundle includes both
app languages. Meson installs the AppStream metadata, desktop file, icon and licenses. The desktop
file uses `StartupWMClass=fromscratch`, matching the GTK window's X11 class.
`FROMSCRATCH_RELEASE_DIR` sets an alternate output directory for either script.

`Native CI` runs XCTest and a portable launch on Apple Silicon. Its x86_64 Linux job builds the
Flatpak with the GNOME SDK, runs the Meson tests and installs the bundle for an X11 smoke test.
The smoke test edits a copied 1.6 fixture under the Flatpak's app data directory. CI also uploads
the tested Flatpak as a workflow artifact. The Electron release workflow handles `v1.*.*` tags.

The folding probes and run commands are in `prototype/folding:shared/folding-prototype.md`.
AppKit uses TextKit 1 null glyphs and retains the full `NSTextStorage` for native Copy and Find.
GTK hides complete child lines when a following line exists and reads invisible text explicitly for
Copy, Cut and autosave. Search uses an untagged buffer and maps selections by character offset.
GTK generates replacement edits on that buffer before replaying them as one undo group on the
note. This keeps unrelated folds intact.
Fold positions share 1.x's CR/LF line boundaries and UTF-16 columns. Note and fold settings pass
through the same autosave queue, in that order.

## Status (2026-12-14)

Done and verified:
- Modernization (Electron 45, React 19, esbuild, Sass modules), lint clean
- Smoke tests on macOS arm64 and Linux arm64/x86_64 (Docker + Xvfb); CI green on macOS and Ubuntu
- Existing upstream data loads correctly (content, light theme, font size, folds)
- Signed + notarized macOS build installed locally in `/Applications`
- AppImage + deb build; installed .deb launches
- **v1.5.0 released** (2026-11-30): Linux packages from the release workflow, macOS DMG/ZIP built and
  notarized locally (GitHub had no macOS runner); all five signing secrets are set in the repository
- **v1.6.0** (2026-12-14): system theme + accent colour; macOS built locally with
  `npm run release-macos` because CI notarization failed with HTTP 401
- Cleanup (2026-12-14): dependencies and Actions updated, Node 26 in CI, Dependabot, Prettier in
  lint, own maintainer/author, upstream FUNDING/issue template and Windows icon removed, issues
  enabled, About website → latest release

Open:
- Test on a real Linux desktop, including Wayland, the AppArmor sandbox note above, and that
  light/dark and the accent colour follow GNOME/KDE settings (portal path not yet verified)
- CI notarization: `APPLE_APP_SPECIFIC_PASSWORD` is invalid (HTTP 401); deliberately not fixed, local
  `npm run release-macos` is the standard path (see Releasing, step 4)
- macOS 27 marks `hdiutil attach/detach` as deprecated (in favour of `diskutil image`); electron-builder's
  DMG step uses hdiutil, so DMG builds may break on a future macOS until electron-builder adapts
