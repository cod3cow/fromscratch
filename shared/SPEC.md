# FromScratch 2.0 – specification

FromScratch 2.0 is a native rewrite: **macOS** in Swift/AppKit (`macos/`), **Linux** in Vala with GTK4,
libadwaita and GtkSourceView 5 (`linux/`). Neither uses third-party libraries beyond the platform
toolkit. This document is the single source of truth for both: behaviour that differs between the
two is either stated per platform here or is a bug.

The reference implementation is FromScratch 1.6.0 (Electron, `src/` on `master`). Every item below
was taken from that code. Former open questions are marked **Decided** (see section 10).

Status legend: **keep** (same behaviour), **native** (replaced by the platform's own equivalent),
**drop** (not carried over), **new** (not in 1.6.0).

## 1. Data and compatibility

Data compatibility is a hard requirement: 2.0 must read data written by 1.4.3–1.6.x, and 1.6.x must
still be able to read what 2.0 writes (users may switch back).

### 1.1 Location

- Default: `~/.fromscratch/` on both platforms (also for Flatpak; needs
  `--filesystem=~/.fromscratch:create`, see 9.2).
- `--portable [DIR]`: data in `DIR`, or `./userdata` relative to the current working directory when
  `DIR` is omitted. **keep**
- Development builds use `~/.fromscratch/dev/`. **keep**
- Create the directory (recursively) on start.

### 1.2 Files

| File | Content | Written by 2.0 |
|---|---|---|
| `content.txt` | The note, UTF-8, stored verbatim (no added trailing newline, no BOM) | yes |
| `fontSize` | JSON number, font scale factor, see 4.3 | yes |
| `folds` | JSON `{"folds": [[line, ch], ...]}`, see 5.5 | yes |
| `windowstate` | JSON `{"bounds": {"x", "y", "width", "height"}, "isMaximized": bool}` | yes |
| `theme` | JSON string `"system"`, `"light"` or `"dark"` | yes |
| `lightTheme` | JSON bool, the *resolved* appearance (true = light) for older versions | yes |
| `hideUpdateMessage` | JSON `{"version": "X.Y.Z"}` | yes (macOS) |

- Each setting is one file named after the key, containing the value as JSON (the node-localstorage
  `JSONStorage` format of 1.x). Keys are plain ASCII, so the file name is the key itself.
- Read errors or invalid JSON in a setting → use the default for that setting, log, carry on. Never
  crash on bad data, never overwrite `content.txt` because a setting is broken.
- Unknown files in the directory are left alone.
- `theme` missing → `lightTheme: true` maps to `light`, anything else to `system`.
- `windowstate.bounds`: on Linux under Wayland, x/y cannot be set or read; only width/height apply
  there. Values that would place the window off-screen are ignored (window centred instead). **new**
  (1.6.0 had no off-screen check)

### 1.3 Saving

**Changed** from 1.6.0, which wrote the whole file synchronously on every keystroke, non-atomically.

- Save 300 ms after the last change (debounced), and immediately on quit, on window close and when
  the app loses focus or is hidden.
- Atomic write: write `content.txt.tmp` in the same directory, flush, rename over `content.txt`.
  A crash at any point leaves either the old or the new content, never a truncated file.
- Settings are written the same way (they are tiny, so no debounce needed except `windowstate`,
  250 ms, and `folds`, 300 ms).
- If saving fails (disk full, permissions): show a non-modal, persistent warning in the window and
  keep retrying on the next change. **new** (1.6.0 only logged it)
- Content missing → show the welcome text (6.1) and do not write it until the user changes something.
  1.6.0 behaves like this already; keep.

### 1.4 Single instance

- One instance per data directory. Starting a second instance for the same directory focuses the
  existing window and exits. Portable instances and dev builds run next to the installed app.
- Implementation: an advisory lock (`flock`) on `~/.fromscratch/.lock` (or `<portable dir>/.lock`),
  plus a way to bring the running instance forward:
  - macOS: `NSRunningApplication` for the default location (LaunchServices already keeps one
    instance per bundle); for portable mode, the lock alone (second instance just exits with a
    message).
  - Linux: `GtkApplication` with application id `eco.schmidt.FromScratch` gives single instance and
    "activate the existing window" via D-Bus. Portable/dev instances use `G_APPLICATION_NON_UNIQUE`
    plus the lock.
- The `.lock` file is new in the data directory; 1.x ignores it.

## 2. Command line

- `--portable [DIR]` (see 1.1) and `-h` / `--help` (prints usage, exits 0). **keep**
- **Decided:** also accept a file-free `--version`. **new**

## 3. Window

### 3.1 Common

- One window. Closing it quits the app (also on macOS – a scratchpad without its window has no
  purpose). **keep**
- Default size 550 × 450, minimum 300 × 200. Restore size, position and maximized state from
  `windowstate`; save on resize/move (debounced 250 ms) and on close. Fullscreen is not saved.
- Window title: "FromScratch".
- No drag and drop of files into the window (1.6.0 blocked it). **Decided:** dropped text
  is inserted like a paste, dropped files are ignored – that is what native text views do by default.
- Spell checking, autocorrect, smart quotes, smart dashes, text replacement: **off** (it is a code-ish
  scratchpad; Fira Code ligatures rely on the literal characters). **keep**
- No zoom by pinch / Ctrl+scroll. **keep**

### 3.2 macOS

- Full-size content view, transparent title bar, no title text, window draggable by its top area.
- Traffic lights inset 20 px from the left and top, lined up with the text start (`--text-inset`).
  Implementation: an empty `NSToolbar` with `.unified` style gives this inset natively (like Finder
  and Notes) – no manual button positioning. **native**
- Background: `NSVisualEffectView` with material `.underWindowBackground`, state `.active`,
  behind the text view, with a 35 % tint of the background colour on top (the CSS
  `color-mix(bg 35%, transparent)`). **native**
- Minimum macOS version: 13. **keep** – the installed 1.6.0 already declares
  `LSMinimumSystemVersion 13.0` (Electron 45's minimum; AGENTS.md says "12+", which is outdated).
  Every Apple Silicon Mac can run 13 or later.
- Apple Silicon only. **keep**

### 3.3 Linux

- `AdwApplicationWindow` with a normal, movable window. Header bar: **Decided:** a flat,
  title-less `AdwHeaderBar` that blends into the editor (like GNOME Text Editor) with the main menu
  (6.4) as a `GtkMenuButton`; 1.6.0 had a classic frame plus a hidden menu bar shown with Alt.
- Opaque background in the view colour (no blur on Linux).
- App id / `StartupWMClass` / desktop file: `eco.schmidt.FromScratch` (reverse-DNS, required by
  Flatpak). **Changed** from `fromscratch` in 1.6.0; the deb must install the desktop file under the
  new name.

## 4. Appearance

### 4.1 Light / dark

- Setting `theme`: `system` (default), `light`, `dark`.
  - macOS: `NSApp.appearance = nil / .aqua / .darkAqua`. **native**
  - Linux: `AdwStyleManager.color_scheme = DEFAULT / FORCE_LIGHT / FORCE_DARK`. **native**
- Toggle (Cmd/Ctrl+I): flip the *shown* appearance; if the result equals the system appearance, store
  `system` instead, so toggling twice always returns to following the OS. **keep**
- Menu: View → Appearance → Follow system / Light / Dark (radio). **keep**
- Write `lightTheme` with the resolved appearance whenever the theme changes. **keep**
- Appearance changes animate (0.3 s cross-fade) unless "reduce motion" is set. **keep** (platform
  default transitions are fine).

### 4.2 Colours

Taken from 1.6.0 (`_variables.scss`). Contrast ratios computed against the background.

| Token | Dark | Light |
|---|---|---|
| background | `#1e1e1e` | `#fbfbfb` |
| text | `#d6d6d6` (12.6:1) | `#2b2b2b` (13.8:1) |
| text strong | `#f2f2f2` | `#000000` |
| accent fallback | `#3584e4` | `#1c71d8` |

Derived (translucent, so they work over vibrancy): active line 6 % text, fold markers 35 % text,
scrollbar 18 % / hover 35 % text, selection 35 % accent (unfocused window: 18 % text), search match
25 % accent, surface (banners, bars) 12 % text / hover 20 % text.

- **native**: on macOS the system accent comes from `NSColor.controlAccentColor` and the selection
  from `selectedTextBackgroundColor` / `unemphasizedSelectedTextBackgroundColor` (they already behave
  as above, including the neutral colour when the window is inactive). On Linux libadwaita (≥ 1.6)
  provides the portal accent colour as `AdwStyleManager.accent_color` and `@accent_bg_color` in CSS.
  Prefer these system colours over the table where they exist; the table is the fallback and the
  look to match.
- The cursor (caret) uses the accent colour, 2 px wide. **keep**
- WCAG 2.2 AA: text ≥ 4.5:1, fold markers / UI components ≥ 3:1 against the actual background (check
  both themes; on macOS against the vibrancy over white and black desktops). 1.6.0's
  fold markers at 35 % text are below 3:1 when not hovered; raise to ≥ 3:1.

### 4.3 Font

- Fira Code (OFL), bundled, with contextual ligatures enabled (`->`, `=>`, `|>` …).
  - macOS: the *Retina* weight (as in 1.6.0). Linux: *Regular*. **keep**
  - Register the font privately (macOS `ATSApplicationFontsPath` / `CTFontManagerRegisterFontsForURL`;
    Linux: install into the app's data dir and load via fontconfig `FcConfigAppFontAddFile`, or ship
    it in the Flatpak). Never install it system-wide.
- Base size 16 px × `fontSize` factor; factor range 0.5–2.5 in steps of 0.1, default 1. Line height
  1.25.
- Cmd/Ctrl + `=` or `+`: +0.1. Cmd/Ctrl + `-`: −0.1. Cmd/Ctrl + `0`: reset to 1. Save `fontSize`
  immediately. **keep**

### 4.4 Layout

- Text inset: 20 px left and right, fixed (does not grow with the window or the font).
- Top padding 3 rem (48 px at factor 1) so text starts below the traffic lights; bottom padding 4 rem
  (allow scrolling the last line up from the bottom edge).
- Line wrapping on, no horizontal scrolling. No line numbers.
- Active line highlighted (6 % text, fading out towards the right edge – **Decided:** plain
  band without the gradient; the gradient was a CSS nicety).
- Overlay scrollbars. **native** (both platforms do this by default).
- Fold markers sit in the left inset, just in front of the text (see 5.5).
- 1.6.0 faded text out under the top and bottom edges on Linux. **drop** (native views do not; it
  also lowered contrast).

## 5. Editor behaviour

### 5.1 Indentation

- Tabs, displayed 4 columns wide. **keep**
- Enter: new line with the previous line's leading whitespace copied. **keep**
- Tab with no selection: insert a tab. Tab with a selection spanning lines: indent those lines.
  Shift+Tab: unindent the current or selected lines. **keep**
- Cmd/Ctrl + `[` / `]` do **not** indent (they fold, 5.5). **keep**

### 5.2 Line operations

| Shortcut (macOS / Linux) | Action | Status |
|---|---|---|
| Cmd+↑ / Ctrl+↑ | Move the current line (or all selected lines) up | keep |
| Cmd+↓ / Ctrl+↓ | Move line(s) down | keep |
| Cmd+D / Ctrl+D | Delete the current line(s) | keep |

Cmd+↑/↓ means "go to start/end of document" everywhere else on macOS. **Decided:** keep
the 1.6.0 binding (users rely on it) and offer start/end of document via Cmd+Home/End and Fn variants,
which work by default.

Standard text-navigation keys (word/line movement, emacs-style Ctrl bindings on macOS, undo/redo,
select all, cut/copy/paste) are the platform's own. **native**

Note: 1.6.0 imported CodeMirror's Sublime keymap but never activated it (`keyMap` was not set), so
none of those bindings were live. Nothing to carry over.

### 5.3 Checkboxes

Cmd/Ctrl + `L` and Cmd/Ctrl + `/`, for every line touched by the selection(s):

- Line empty or whitespace only → append `[ ] ` at the end of the line.
- Line (after leading whitespace) starts with `[✓] ` → replace with `[ ] `.
- Starts with `[ ] ` → replace with `[✓] `.
- Otherwise → insert `[ ] ` after the leading whitespace.

The check mark is U+2713. One undo step for the whole toggle. **keep**

### 5.4 Search, replace, jump to line

1.6.0 used CodeMirror's dialogs at the top of the window:

- Cmd/Ctrl+F: persistent search bar. Enter = next match, Shift+Enter = previous, Esc = close and
  clear highlights. All matches highlighted, plus markers on the scrollbar.
- Query `/pattern/flags` is a regular expression (`i` flag honoured); otherwise plain text,
  case-insensitive if the query is all lower-case, case-sensitive otherwise.
- Shift+Cmd/Ctrl+F: replace, confirming each match (Yes / No / All / Stop).
  Shift+Cmd/Ctrl+R: replace all. Regex replacements support `$1`…
- Cmd/Ctrl+G: jump to line. Accepts `N`, `N:C` (line:column), `+N` / `-N` (relative), `N%`.

2.0:

- Linux: `GtkSourceSearchContext` + `GtkSourceSearchSettings` provide plain/regex, case handling,
  highlight all and replace natively; build a search bar (`GtkSearchBar`, like GNOME Text Editor) on
  top of it. Same shortcuts. **native**
- macOS: **Decided: native find bar, no regex.** The native find bar (`NSTextFinder`,
  `usesFindBar`) gives search, replace, highlight-all and scrollbar markers for free and matches
  every other Mac app, but has **no regular expressions** (only contains / starts with / whole word /
  ends with, ignore case).
  Use the native find bar (Cmd+F, Cmd+G / Shift+Cmd+G for next/previous as on every Mac,
  Cmd+Option+F for replace) and drop regex on macOS. Alternative: a custom search bar with regex
  via `NSRegularExpression` – rejected: more code, non-standard look.
- Jump to line: small native input (macOS: sheet or popover; Linux: popover), same syntax as above.
  On macOS Cmd+G is taken by "find next" if the native find bar is used →
  Cmd+L is the macOS convention for "jump to line" (Xcode, BBEdit), but Cmd+L is the checkbox key;
  use Ctrl+G on macOS (as in many editors), Ctrl+G on Linux unchanged. Update the shortcut list.

### 5.5 Folding

The most involved part; both platforms implement it themselves (GtkSourceView 5 has no folding).

- Indentation of a line = the display column of its first non-whitespace character, with tabs
  advancing to the next multiple of 4 (so a tab and four spaces are equal). Whitespace-only lines
  have no indentation and are skipped when comparing.
- Fold range by indentation: a line `L` (non-blank) starts a fold if the next non-blank line is
  indented deeper. The range runs from the end of `L` to the end of the last following line that is
  indented deeper than `L`; it stops at the first non-blank line indented the same or less. Blank
  lines inside are included, trailing blank lines are not.
- Cmd/Ctrl + `K`, `[`, `]`: if the cursor line is folded, unfold it; if it starts a fold, fold it.
  Otherwise scan upwards for the nearest line whose (unfolded) fold range contains the cursor line
  and fold that one; if none does, do nothing. **Changed:** 1.6.0 folded the nearest foldable line
  above even when the cursor was outside its range (e.g. on the line after a block).
- Fold all / Unfold all fold every foldable line from the top (outer blocks win) / remove all folds.
- Folded text is replaced by a widget ` … ` (6 % text background, rounded), clicking it unfolds.
  Editing that touches the folded range unfolds it.
- Fold markers: a small disclosure triangle in the left inset in front of each foldable line,
  visible on hover, always visible (and pointing right) while folded; clicking toggles.
- Persist: after any fold, unfold or text change (debounced 300 ms) write
  `folds = {"folds": [[line, ch], ...]}` – one entry per folded range, `line` 0-based, `ch` = UTF-16
  code-unit offset of the fold start (= end of line `L`), ordered from the last fold in the document
  to the first (readers accept any order; nested folds are allowed). On start, fold each entry's
  line; entries that are out of range or no longer start a fold are skipped (1.6.0 scanned upwards
  instead and could fold something else).
- UTF-16 offsets keep compatibility with 1.x (JavaScript strings). Swift's `NSString` is UTF-16;
  GTK uses UTF-8 byte/char offsets → convert on Linux.
- Copying a selection that contains a fold copies the full hidden text. **keep**
- Search reaches into folded text and unfolds a fold when a match inside it is selected.
  **Decided:** yes (1.6.0 did not; it found the match but left it hidden).
- 1.6.0 had no "fold all" / "unfold all". **Decided:** add them to the View menu without
  shortcuts. **new**

### 5.6 Other keys

| Shortcut | Action | Status |
|---|---|---|
| Cmd/Ctrl+S | Show "Already saved! ;)" toast for 1 s at the bottom centre, slides in/out | keep |
| Cmd/Ctrl+W | Quit (closes the only window) | keep |
| Cmd/Ctrl+Q | Quit | keep |
| F11 | Toggle fullscreen; Esc leaves fullscreen | keep |
| macOS: Ctrl+Cmd+F | Toggle fullscreen (macOS standard, via the window menu) | new |
| F1 | Show / hide the shortcut overview | keep |
| Cmd/Ctrl+R | Swallowed in 1.6.0 (no reload) | drop (nothing to reload) |
| Linux: Alt | Showed the hidden menu bar | drop (header bar menu, 3.3) |

**Decided:** on Linux also add Ctrl+? for the shortcut overview (GNOME convention, opens an
`AdwShortcutsDialog`/`GtkShortcutsWindow`); on macOS show the overview from Help → Keyboard Shortcuts
as a sheet (F1 needs Fn on most Mac keyboards).

## 6. UI texts and menus

### 6.1 Welcome text (when `content.txt` does not exist)

Verbatim from 1.6.0 (`\t` = tab):

```
|> Welcome to FromScratch.


This app saves everything you type automatically, there's no need to save manually.

You can type neat arrows like these: ->, -->, ->> and =>, courtesy of the font "Fira Code".

	FromScratch also does automatic indenting
	and more. So delete this text & let's go!
```

### 6.2 Languages

1.6.0 is English only. **Decided:** English and German, following the system language
(macOS: `.xcstrings`; Linux: gettext). No in-app language switch – native apps follow the system
(macOS also offers per-app language in System Settings). The welcome text is only shown on first
start, so translating it is cheap. **new**

### 6.3 Update check (macOS only)

- 5 s after start, `GET https://api.github.com/repos/cod3cow/fromscratch/releases/latest`
  (`Accept: application/vnd.github+json`). Ignore errors and non-200 silently. Tag `vX.Y.Z` (or
  `X.Y.Z`); if newer than the running version and not equal to `hideUpdateMessage.version`, show a
  banner at the top: "There's an update available! Get version X.Y.Z" with a close (×) button.
  Click → open the release page in the browser; × → store `hideUpdateMessage`. **keep**
- Linux: **drop** – Flatpak/Flathub and distro packages update themselves.
- **Decided:** keep GitHub as the source for now; once the repo moves or GitHub should be
  avoided, switch to a static `latest.json` on an own domain (one constant).

### 6.4 Menus

macOS (menu bar): FromScratch (About, Website, Support, Check for updates, Hide/Show, Quit) · Edit
(Undo, Redo, Cut, Copy, Paste, Select All, Find submenu) · View (Toggle light/dark, Appearance ▸,
Increase/Decrease/Reset font size, Fold all / Unfold all, Enter Full Screen) · Window · Help
(Keyboard Shortcuts). "About" shows the standard About panel (1.6.0 opened the website).

Linux (header bar menu): Appearance (as a style switcher like GNOME Text Editor), font size −/reset/+,
Keyboard Shortcuts, About (`AdwAboutDialog` with website, issue tracker, credits to Kilian Valkhof).

Links: website `https://github.com/cod3cow/fromscratch`, support `…/issues`, releases
`…/releases/latest`.

### 6.5 Shortcut overview

Lists every shortcut from sections 4–5 with the platform's modifier names (⌘ ⇧ ⌥ on macOS, Ctrl /
Shift / Alt on Linux). 1.6.0 showed it as an in-window overlay; 2.0 uses the native form (5.6).

## 7. Accessibility

- Native text views give VoiceOver (macOS) and Orca (Linux) support for the text itself – a clear
  improvement over CodeMirror 5. Do not break it: custom fold widgets, toast, banner and search bar
  need accessible labels/roles, the toast should be announced (`NSAccessibility.post` /
  `gtk_accessible_announce`).
- Everything reachable by keyboard; visible focus.
- Respect "reduce motion" (no slide animations) and "increase contrast" (macOS: drop translucency,
  stronger fold markers).
- Contrast per 4.2.

## 8. Performance targets

Measured on the release build, compared with 1.6.0 (258 MB installed, ~420 MB RAM in 4 processes):

- App size: macOS < 10 MB, Linux package < 5 MB (excluding the shared GNOME runtime for Flatpak).
- Memory after start with a 100 KB note: < 60 MB.
- Cold start to editable text: < 300 ms.
- Typing stays smooth (no dropped frames) in a 1 MB note; saving never blocks the UI thread (write
  on a background queue).

## 9. Build, packaging, release

### 9.1 macOS

- Xcode project in `macos/`, Swift, AppKit, no Swift packages. Builds with `xcodebuild` from the
  command line.
- Bundle id `eco.schmidt.FromScratch`, Developer ID signing (team `46G968G89X`), hardened runtime
  (no JIT entitlement needed any more), notarization via the `fromscratch` notarytool keychain
  profile.
- Distribution: notarized ZIP and DMG (DMG via `hdiutil` while it works, `diskutil image` later;
  see the deprecation note in AGENTS.md). **Decided:** ZIP + DMG as now.
- 1.6.0 has `CFBundleVersion` = `CFBundleShortVersionString` = `1.6.0`; 2.0 keeps that scheme
  (`2.0.0`), so macOS treats it as a newer version of the same app.

### 9.2 Linux

- Meson project in `linux/`, Vala, dependencies: GTK ≥ 4.14, libadwaita ≥ 1.6, GtkSourceView 5.
- Flatpak manifest (GNOME runtime), app id `eco.schmidt.FromScratch`; permissions: Wayland/X11
  fallback, `--filesystem=~/.fromscratch:create`, network (update check is off on Linux, so
  **Decided:** no network permission at all). AppStream metainfo, desktop file, icon.
- additionally a `.deb` built natively on Debian/Ubuntu (needs distro packages new
  enough: Debian 13, Ubuntu 24.10+). **Decided:** Flatpak first, deb later if asked for. AppImage is
  dropped (poor fit for GTK4/libadwaita).

### 9.3 Testing

- Logic without UI (fold ranges, checkbox toggle, indentation, jump-to-line parsing, settings
  read/write, version comparison) as plain functions with unit tests: XCTest on macOS, GLib test
  framework (`meson test`) on Linux. Both use the shared cases in `shared/fixtures/`.
- Compatibility fixtures: data directories as written by 1.4.3 and 1.6.0; tests load them and check
  the result, and check that 2.0's output is readable as 1.x would read it.
- Smoke test per platform: launch with `--portable <tmp>`, wait for the window, quit; headless Linux
  via `xvfb-run` or a Wayland headless compositor.
- CI: macOS and Linux build + tests. Releases as in AGENTS.md (local macOS release script).

### 9.4 Repository

```
macos/            Xcode project (Swift/AppKit)
linux/            Meson project (Vala/GTK4), Flatpak manifest
shared/           SPEC.md, fixtures/, icons, Fira Code, welcome text
```

The Electron sources (`src/`, `scripts/`, `package.json` …) stay until both native versions reach
feature parity, then they are removed in one commit and 2.0 is released.

## 10. Decisions (all proposals approved 2026-12-15)

1. Data: show welcome text without writing it until edited (1.3) – decided: keep.
2. `--version` flag (2) – decided: add.
3. Dropped text inserted like a paste (3.1) – decided: yes.
4. Linux header bar instead of classic frame + Alt menu (3.3) – decided: yes.
5. Fold markers ≥ 3:1 contrast (4.2) – decided: yes.
6. Active line without gradient (4.4) – decided: yes.
7. Keep Cmd+↑/↓ for moving lines on macOS (5.2) – decided: keep.
8. macOS search: native find bar without regex (no custom regex bar) (5.4) – decided: native.
9. Jump to line on Ctrl+G on macOS (5.4) – decided: yes.
10. Search unfolds folds containing the match (5.5) – decided: yes.
11. Fold all / Unfold all in the View menu (5.5) – decided: add.
12. Shortcut overview via native dialogs, Ctrl+? on Linux (5.6) – decided: yes.
13. English + German, following the system (6.2) – decided: yes.
14. Update source stays GitHub for now (6.3) – decided: yes.
15. macOS distribution ZIP + DMG (9.1) – decided: yes.
16. Flatpak without network permission (9.2) – decided: yes.
17. Flatpak first, deb later, no AppImage (9.2) – decided: yes.
