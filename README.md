### Made by [@kilianvalkhof](https://twitter.com/kilianvalkhof)

#### Other projects:

- 💻 [Polypane](https://polypane.app) - Develop responsive websites and apps twice as fast on multiple screens at once
- 🖌️ [Superposition](https://superposition.design) - Kickstart your design system by extracting design tokens from your website

---

<img src="resources/icon.png" width="128" alt="FromScratch icon">

FromScratch
===========

## A simple but smart note-taking app

FromScratch is a little app that you can use as a quick note taking or todo app.</p>

* Small and simple, the only UI is the text you type
* Saves on-the-fly, no need to manually save
* Automatic indenting
* Note-folding
* Use checkboxes to keep track of your TODO's
* Powerful keyboard control
* Replaces common syntax with symbols, such as arrows
* Dark and Light theme
* Portable mode support
* Free


### Shortcuts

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
* <kbd>cmd/ctrl+i</kbd> - Toggle between light and dark theme
* <kbd>alt</kbd> - show or hide menu (Linux only)
* <kbd>cmd/ctrl+s</kbd> - ...this does nothing.

## Download
Downloads for macOS and Linux: https://github.com/cod3cow/fromscratch/releases

Supported platforms: macOS 12 (Monterey) or newer on Apple Silicon, and 64-bit Linux (X11 and Wayland). Windows is no longer supported.

For Arch users, [FromScratch is available on AUR](https://aur.archlinux.org/packages/fromscratch-bin/)

For macOS, you can also install FromScratch via Homebrew: ```$ brew install --cask fromscratch```

### Development

Requires Node.js 22.12 or newer (Node 24 LTS recommended).

```sh
git clone https://github.com/cod3cow/fromscratch.git
cd fromscratch && npm install

# build and run
npm start

# development mode: rebuilds on change, reloads the window, separate data directory (~/.fromscratch/dev)
npm run dev

# lint and smoke test (starts the real app with a throwaway data directory)
npm run lint
npm run smoke-test        # on headless Linux: xvfb-run -a npm run smoke-test
```

The Electron binary is downloaded on first use. Behind a TLS-inspecting corporate proxy, let Node use the
system certificate store: `NODE_OPTIONS=--use-system-ca npm start`.

### Packaging

```sh
npm run package-macos     # release/*.dmg and *.zip for Apple Silicon
npm run package-linux     # release/*.AppImage and *.deb
```

Without a signing certificate the macOS build is ad-hoc signed; users have to allow it once under
*System Settings → Privacy & Security*. To sign and notarize, set `CSC_LINK`/`CSC_KEY_PASSWORD` (or `CSC_NAME` for
a keychain identity) together with `APPLE_ID`, `APPLE_APP_SPECIFIC_PASSWORD` and `APPLE_TEAM_ID`. See
`electron-builder.config.cjs` and `.github/workflows/ci.yml`.

Locally, the safest way is to keep the notarization credentials in the keychain:

```sh
# once: store the app-specific password in the keychain (prompts for it)
xcrun notarytool store-credentials "fromscratch" --apple-id <apple-id> --team-id <team-id>

# sign with the Developer ID certificate from the keychain and notarize
CSC_NAME="<Name> (<team-id>)" APPLE_KEYCHAIN_PROFILE=fromscratch npm run package-macos
```

Do not set `APPLE_KEYCHAIN` unless the profile lives in a specific keychain file; without it, `notarytool`
looks in the default location used by `store-credentials`.

### Releasing

Push a tag that matches the version in `package.json` (e.g. `v1.5.1`). The Release workflow builds
all packages and creates a draft release on GitHub; `npm run release-macos` (on a Mac) replaces the
macOS files with a notarized build. Publish the draft to make the in-app update check pick it up.
See `AGENTS.md` for details.

### Command Line Arguments
**Portable Mode**
`--portable`

Lets you store all the files FromScratch generates in a specified location, such as a USB-stick or
other portable storage device. In this mode both the configuration files as well as your text content will be stored in
a "userdata" directory alongside the FromScratch executable, or when given a directory as an argument, will store
the files there.

You can also use this to store the FromScratch configuration files, and the text content, in a synced cloud storage
folder.

```
# run FromScratch in portable mode, saving data in application directory.
fromscratch --portable
```

```
# run FromScratch in portable mode, saving data in custom directory.
fromscratch --portable ~/fromscratch_data
```
**help**
`-h, --help`

Prints help information

### FAQ
*Where is my data saved?*

Your data is saved in a plain text file content.txt in ~/.fromscratch.

*Can my data be saved in an alternate directory?*

Yes! See the **portable mode** section under the **Command Line Arguments** heading above.

### Credits

FromScratch is built upon these open source projects:
	<a href="http://electron.atom.io">Electron</a>,
	<a href="https://facebook.github.io/react/">React</a>,
	<a href="https://github.com/tonsky/FiraCode">Fira Code</a> and
	<a href="http://codemirror.net/">CodeMirror</a>, and was originally based on
	<a href="https://github.com/chentsulin/electron-react-boilerplate">Electron-react-boilerplate</a>.

Thanks to @bittersweet for helping me set up IPC to work around a particularly nasty bug, @chentsulin for the electron-react-boilerplate, and @ctrauma for the portable bits.
