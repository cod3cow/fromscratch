// electron-builder configuration (https://www.electron.build/configuration).
//
// macOS signing:
//   - With a Developer ID certificate (CSC_LINK + CSC_KEY_PASSWORD, or CSC_NAME for a keychain identity)
//     the app is signed with the hardened runtime and, if APPLE_ID / APPLE_APP_SPECIFIC_PASSWORD /
//     APPLE_TEAM_ID (or APPLE_API_KEY / APPLE_API_KEY_ID / APPLE_API_ISSUER) are set, notarized.
//   - Without one, the app is ad-hoc signed so it still launches on Apple Silicon (users have to
//     confirm it once under System Settings → Privacy & Security).
const hasSigningIdentity = Boolean(process.env.CSC_LINK || process.env.CSC_NAME);

/** @type {import('electron-builder').Configuration} */
module.exports = {
  productName: 'FromScratch',
  appId: 'eco.schmidt.FromScratch',
  files: ['dist/**/*', 'package.json'],
  directories: {
    buildResources: 'resources',
    output: 'release',
  },
  mac: {
    category: 'public.app-category.productivity',
    icon: 'resources/icon.icns',
    // Apple Silicon only: macOS 26 is the last release for Intel Macs.
    target: [
      { target: 'dmg', arch: ['arm64'] },
      { target: 'zip', arch: ['arm64'] },
    ],
    identity: hasSigningIdentity ? undefined : '-',
    hardenedRuntime: hasSigningIdentity,
    gatekeeperAssess: false,
    entitlements: 'build/entitlements.mac.plist',
    entitlementsInherit: 'build/entitlements.mac.plist',
  },
  dmg: {
    icon: 'resources/icon.icns',
    window: { width: 540, height: 380 },
    contents: [
      { x: 130, y: 220 },
      { x: 410, y: 220, type: 'link', path: '/Applications' },
    ],
  },
  linux: {
    icon: 'resources/icon.png',
    target: ['AppImage', 'deb'],
    category: 'Utility',
    // Electron uses package.json desktopName as Wayland app_id / X11 WM_CLASS; this names the
    // installed .desktop file and StartupWMClass to match, so the window maps to its launcher.
    syncDesktopName: true,
    synopsis: 'Simple autosaving scratchpad',
    maintainer: 'Alexander Schmidt <alexander@schmidt.eco>',
  },
};
