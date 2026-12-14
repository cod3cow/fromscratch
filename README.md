<img src="resources/icon.png" width="128" alt="FromScratch icon">

FromScratch
===========

## A simple but smart note-taking app

FromScratch is a little app that you can use as a quick note taking or todo app.

* Small and simple, the only UI is the text you type
* Saves on-the-fly, no need to manually save
* Automatic indenting
* Note-folding
* Use checkboxes to keep track of your TODO's
* Powerful keyboard control
* Replaces common syntax with symbols, such as arrows
* Light and dark theme that follows the system appearance and accent colour (macOS, GNOME, KDE)
* Portable mode support
* Free

> **History:** FromScratch was created by [Kilian Valkhof](https://kilianvalkhof.com)
> ([kilian/fromscratch](https://github.com/kilian/fromscratch)); its last release was 1.4.3 in 2019.
> This continuation, maintained by Alexander Schmidt, brings it up to date for current and future
> versions of macOS and for Linux: a current Electron, a native Apple Silicon build that is signed and
> notarized, and a hardened security model. Your notes and settings from the original version carry
> over unchanged.

## Download

Get the latest version from the [releases page](https://github.com/cod3cow/fromscratch/releases).

| Platform | File |
|---|---|
| macOS 12 (Monterey) or newer, Apple Silicon | `FromScratch-<version>-arm64.dmg` |
| Linux x86_64, any distribution | `FromScratch-<version>.AppImage` |
| Debian, Ubuntu, Linux Mint and derivatives | `fromscratch_<version>_amd64.deb` |

Intel Macs and Windows are not supported.

**macOS:** open the `.dmg` and drag FromScratch into *Applications*.

**Linux (AppImage):**

```sh
chmod +x FromScratch-*.AppImage
./FromScratch-*.AppImage
```

AppImages need FUSE 2; on Ubuntu 22.04 or newer install it with `sudo apt install libfuse2`
(`libfuse2t64` on 24.04 and later).

**Linux (deb):**

```sh
sudo apt install ./fromscratch_*_amd64.deb
```

FromScratch is tested on X11. Wayland should work through Electron's native support but has not been
verified yet.

### Upgrading from the original FromScratch

Install this version in place of the old one (on macOS, replace `/Applications/FromScratch.app`). Notes,
theme, font size and folded sections are read from the same location as before (`~/.fromscratch`).
The Homebrew cask and the AUR package named `fromscratch` still install the original 1.4.3.

FromScratch checks this repository's releases on startup and shows a small banner when a newer version
is available.

## Shortcuts

* <kbd>f1</kbd> - show/hide shortcut overview
* <kbd>cmd/ctrl+up</kbd> - move current line up
* <kbd>cmd/ctrl+down</kbd> - move current line down
* <kbd>cmd/ctrl+d</kbd> - delete current line
* <kbd>cmd/ctrl+w/q</kbd> - close application
* <kbd>cmd/ctrl +/=</kbd> - zoom text in
* <kbd>cmd/ctrl -</kbd> - zoom text out
* <kbd>cmd/ctrl+0</kbd> - reset text size
* <kbd>cmd/ctrl+]/[/k</kbd> - fold note collapsing
* <kbd>cmd/ctrl+f</kbd> - search (you can also use regular expressions, by starting and ending with a /)
* <kbd>shift+cmd/ctrl+f</kbd> - replace
* <kbd>shift+cmd/ctrl+r</kbd> - replace all
* <kbd>cmd/ctrl+g</kbd> - jump to line (you can also use <line>:<character> notation, or go relative lines with +<line> and -<line>)
* <kbd>cmd/ctrl+/</kbd> or <kbd>cmd/ctrl+l</kbd> - Add or toggle a checkbox
* <kbd>f11</kbd> - Toggle fullscreen
* <kbd>cmd/ctrl+i</kbd> - Toggle light/dark; toggling back follows the system again (also under View → Appearance)
* <kbd>alt</kbd> - show or hide menu (Linux only)
* <kbd>cmd/ctrl+s</kbd> - ...this does nothing.

## Command line arguments

**Portable mode:** `--portable [DIRECTORY]`

Stores all files FromScratch generates – settings and your notes – in a "userdata" directory next to
where you start FromScratch, or in the given directory. Use it for a USB stick, or to keep your notes in
a synced cloud folder. A portable instance can run alongside a normal one.

```sh
# portable mode, data in ./userdata
fromscratch --portable

# portable mode, data in a custom directory
fromscratch --portable ~/fromscratch_data
```

On macOS the executable is `/Applications/FromScratch.app/Contents/MacOS/FromScratch`.

**Help:** `-h, --help` prints usage information.

## FAQ

*Where is my data saved?*

In a plain text file, `content.txt`, in `~/.fromscratch`.

*Can my data be saved in an alternate directory?*

Yes, see **portable mode** above.

## Development

Requires Node.js 22.12 or newer (Node 26 LTS recommended).

```sh
git clone https://github.com/cod3cow/fromscratch.git
cd fromscratch && npm install

npm start                 # build and run
npm run dev               # rebuild on change, reload window, separate data in ~/.fromscratch/dev
npm run lint              # ESLint + Prettier check (npm run format fixes formatting)
npm run smoke-test        # starts the real app with a throwaway data directory
                          # (headless Linux: xvfb-run -a npm run smoke-test)

npm run package-macos     # release/*.dmg and *.zip (Apple Silicon, macOS only)
npm run package-linux     # release/*.AppImage and *.deb
```

The Electron binary is downloaded on first use. Behind a TLS-inspecting proxy, let Node use the system
certificate store: `NODE_OPTIONS=--use-system-ca npm start`.

**Releases:** push a tag matching the version in `package.json` (e.g. `v1.5.1`). GitHub Actions builds
all packages and creates a draft release; publish it after review. Without a signing certificate the
macOS build is only ad-hoc signed – `npm run release-macos` replaces it with a notarized build made on
a Mac.

[`AGENTS.md`](AGENTS.md) documents the architecture, the decisions behind it, signing and notarization,
the release process and known pitfalls – read it before making larger changes.

## Contributing

Bugs and ideas are welcome as [issues](https://github.com/cod3cow/fromscratch/issues).

## Credits

FromScratch was created by [Kilian Valkhof](https://kilianvalkhof.com) and is built upon these open
source projects: [Electron](https://www.electronjs.org), [React](https://react.dev),
[Fira Code](https://github.com/tonsky/FiraCode) and [CodeMirror](https://codemirror.net). It was
originally based on [electron-react-boilerplate](https://github.com/electron-react-boilerplate/electron-react-boilerplate).

From the original README: "Thanks to @bittersweet for helping me set up IPC to work around a
particularly nasty bug, @chentsulin for the electron-react-boilerplate, and @ctrauma for the portable
bits."

## License

[MIT](LICENSE)
