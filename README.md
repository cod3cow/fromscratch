<img src="resources/icon.png" width="128" alt="FromScratch icon">

# FromScratch

> [!IMPORTANT]
> FromScratch is now **[Abovo](https://github.com/cod3cow/abovo)**, and development continues there.
> Abovo copies your note and settings from `~/.fromscratch` on its first start and leaves that
> directory unchanged. This repository keeps FromScratch 2.0.0 and the 1.x releases.

FromScratch is a small scratchpad for quick notes and to-dos. It saves as you type and keeps your
note in a plain-text file. Use indentation to organise longer notes, fold sections and turn lines
into checkboxes.

FromScratch 2 uses AppKit on macOS and GTK with libadwaita and GtkSourceView on Linux. The editor
follows the system appearance and offers English and German interfaces.

## Install

Choose the FromScratch 2 package for your platform. [GitHub releases](https://github.com/cod3cow/fromscratch/releases)

| Platform | Package |
| --- | --- |
| macOS 13 or newer, Apple Silicon | `FromScratch-<version>-arm64.dmg` or `FromScratch-<version>-arm64-mac.zip` |
| Linux x86_64, Wayland or X11 | `FromScratch-<version>-x86_64.flatpak` |

On macOS, open the notarized DMG and drag FromScratch into Applications. You can also extract the
ZIP and move the app into Applications. FromScratch checks for published updates on macOS.

On Linux, install the bundle with Flatpak. Flathub supplies the GNOME runtime.

```sh
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user ./FromScratch-2.0.0-x86_64.flatpak
flatpak run eco.schmidt.FromScratch
```

### Upgrade from 1.x

Quit the old app and back up `~/.fromscratch` before switching versions. Version 2 reads the existing
`content.txt`, appearance, font size, folds and window settings from that directory. On macOS,
replace the app in Applications. On Linux, open the installed Flatpak.

## Shortcuts

Press <kbd>F1</kbd> to open the shortcut overview. On macOS you can also use **Help → Keyboard
Shortcuts**, and on Linux you can use <kbd>Ctrl</kbd>+<kbd>?</kbd>.

| Action | macOS | Linux |
| --- | --- | --- |
| Find | Cmd+F | Ctrl+F |
| Find and replace | Option+Cmd+F | Ctrl+Shift+F |
| Go to Line | Ctrl+G | Ctrl+G |
| Toggle a fold | Cmd+K | Ctrl+K |
| Toggle checkboxes | Cmd+L or Cmd+/ | Ctrl+L or Ctrl+/ |
| Move lines | Cmd+↑ or Cmd+↓ | Ctrl+↑ or Ctrl+↓ |
| Show autosave confirmation | Cmd+S | Ctrl+S |
| Toggle fullscreen | F11 or Ctrl+Cmd+F | F11 |

Go to Line accepts a line number, a `line:column` pair, a relative offset such as `+5`, or a
percentage. The Linux find bar also accepts regular expressions such as `/todo/i`.

## Portable mode

Use `--portable [DIRECTORY]` for a separate note and settings. Without a directory argument the app
uses `./userdata`. A portable profile can run alongside the installed app.

```sh
/Applications/FromScratch.app/Contents/MacOS/FromScratch --portable "$HOME/fromscratch-portable"
flatpak run eco.schmidt.FromScratch --portable "$HOME/.fromscratch/portable"
```

Use `--help` for CLI options and `--version` for the version number.

## Development

The macOS app uses Xcode. The Linux app uses Meson and Vala with GTK 4.14+, libadwaita 1.6+ and
GtkSourceView 5.

```sh
xcodebuild -project macos/FromScratch.xcodeproj -scheme FromScratch -derivedDataPath macos/build test

meson setup linux/build linux
meson compile -C linux/build
meson test -C linux/build --print-errorlogs
```

Build instructions, data compatibility and the release process are in the developer notes.
[Developer notes](AGENTS.md)

The shared specification describes the behaviour of both apps. [Specification](shared/SPEC.md)

## Credits and license

Kilian Valkhof created FromScratch, and Alexander Schmidt maintains this continuation.
[Original project](https://github.com/kilian/fromscratch) · [Kilian Valkhof](https://kilianvalkhof.com)

The app is licensed under MIT and bundles Fira Code under the SIL Open Font License.
[MIT license](LICENSE) · [Fira Code](https://github.com/tonsky/FiraCode) · [Font license](shared/fonts/OFL.txt)

From the original README

> Thanks to @bittersweet for helping me set up IPC to work around a particularly nasty bug,
> @chentsulin for the electron-react-boilerplate, and @ctrauma for the portable bits.
