import { execFile } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { app, BrowserWindow, ipcMain, Menu, nativeTheme, net, shell, systemPreferences } from 'electron';
import { JSONStorage } from 'node-localstorage';
import { compareVersions } from 'compare-versions';
import minimist from 'minimist';
import { version as APPVERSION } from '../../package.json';

const isDev = process.env.NODE_ENV === 'development';
const isMac = process.platform === 'darwin';
const isSmokeTest = process.env.FROMSCRATCH_SMOKE_TEST === '1';
const REPO = 'cod3cow/fromscratch';
const REPO_URL = `https://github.com/${REPO}`;
const RELEASES_URL = `${REPO_URL}/releases/latest`;

let mainWindow = null;
let latestVersion = null;

// --- Command line --------------------------------------------------------------------------------

// Packaged apps get [executable, ...args], `electron .` gets [electron, ., ...args].
const argv = minimist(process.argv.slice(app.isPackaged ? 1 : 2), {
  boolean: ['help'],
  string: ['portable'],
  alias: { help: 'h' },
});

if (argv.help) {
  console.log(`Usage: fromscratch [OPTION]...

Optional arguments:
  --portable [DIRECTORY]  run in portable mode, saving data in executable directory, or in alternate path
  -h, --help              show this usage text.
`);
  process.exit(0);
}

// --- Data storage ----------------------------------------------------------------------------------

const getDataLocation = () => {
  if (typeof argv.portable !== 'undefined') {
    const location = path.resolve(argv.portable !== '' ? argv.portable : path.join(process.cwd(), 'userdata'));
    app.setPath('userData', location);
    return location;
  }
  if (isDev) {
    // Keep Chromium profile and single-instance lock apart from an installed FromScratch.
    app.setPath('userData', path.join(app.getPath('appData'), `${app.name}-dev`));
  }
  return path.join(os.homedir(), '.fromscratch', isDev ? 'dev' : '');
};

const storageLocation = getDataLocation();
fs.mkdirSync(storageLocation, { recursive: true });

// The lock is scoped to the userData directory, so it must be taken after getDataLocation(): one
// instance per data location, and portable/dev instances can run next to an installed FromScratch.
if (!app.requestSingleInstanceLock()) {
  console.log(`FromScratch is already running for ${storageLocation}; focusing that window instead.`);
  app.quit();
  process.exit(0);
}

const storage = new JSONStorage(storageLocation);
const contentFile = path.join(storageLocation, 'content.txt');

// Keys the renderer may write. The theme is owned by main (see Appearance below).
const STORAGE_KEYS = new Set(['fontSize', 'folds', 'hideUpdateMessage']);

const getItem = (key, fallback = null) => {
  try {
    const value = storage.getItem(key);
    return value === null || value === undefined ? fallback : value;
  } catch (err) {
    console.error(`Could not read setting "${key}":`, err);
    return fallback;
  }
};

const readContent = () => (fs.existsSync(contentFile) ? fs.readFileSync(contentFile, 'utf8') : null);

// --- Appearance ------------------------------------------------------------------------------------

// 'system' follows the OS light/dark setting; 'light'/'dark' are explicit overrides. The renderer
// styles itself via `prefers-color-scheme`, which Chromium derives from nativeTheme.themeSource.
const THEMES = ['system', 'light', 'dark'];
const DARK_BACKGROUND = '#1e1e1e'; // keep in sync with $dark-bg in styles/_variables.scss
const LIGHT_BACKGROUND = '#fbfbfb'; // keep in sync with $light-bg

const loadTheme = () => {
  const theme = getItem('theme');
  if (THEMES.includes(theme)) return theme;
  // Data from upstream 1.4.3 only knows `lightTheme`; its default (dark) becomes "follow the system".
  return getItem('lightTheme', false) ? 'light' : 'system';
};

let theme = loadTheme();

const setTheme = next => {
  theme = next;
  // Drives prefers-color-scheme, the macOS vibrancy material, traffic lights and native UI.
  nativeTheme.themeSource = theme;
  try {
    storage.setItem('theme', theme);
    // Keep `lightTheme` meaningful for older FromScratch versions reading the same data.
    storage.setItem('lightTheme', !nativeTheme.shouldUseDarkColors);
  } catch (err) {
    console.error('Could not save theme:', err);
  }
  buildMenu();
};

// Flips what is currently shown. Landing on the system's own appearance switches back to 'system',
// so toggling twice always returns to following the OS.
const toggleTheme = () => {
  const wantDark = !nativeTheme.shouldUseDarkColors;
  // nativeTheme only reports the OS appearance while themeSource is 'system'. Switching is
  // synchronous, so nothing is repainted in between.
  nativeTheme.themeSource = 'system';
  const systemIsDark = nativeTheme.shouldUseDarkColors;
  setTheme(wantDark === systemIsDark ? 'system' : wantDark ? 'dark' : 'light');
};

const windowBackground = () => (nativeTheme.shouldUseDarkColors ? DARK_BACKGROUND : LIGHT_BACKGROUND);

// Accent colour as "#rrggbb", or null when the system does not provide one (the CSS has a fallback).
let accentColor = null;

const toHex = channels =>
  `#${channels
    .map(c =>
      Math.round(Math.min(Math.max(c, 0), 255))
        .toString(16)
        .padStart(2, '0')
    )
    .join('')}`;

const readAccentColor = () =>
  new Promise(resolve => {
    if (isMac) {
      const rgba = systemPreferences.getAccentColor(); // "rrggbbaa"
      resolve(/^[0-9a-f]{6}/i.test(rgba) ? `#${rgba.slice(0, 6).toLowerCase()}` : null);
      return;
    }
    if (process.platform !== 'linux') {
      resolve(null);
      return;
    }
    // XDG desktop portal (GNOME 47+, KDE Plasma 6): org.freedesktop.appearance accent-color is an
    // sRGB triple of doubles in [0, 1]; values outside that range mean "not set".
    execFile(
      'gdbus',
      // prettier-ignore
      [
        'call', '--session',
        '--dest', 'org.freedesktop.portal.Desktop',
        '--object-path', '/org/freedesktop/portal/desktop',
        '--method', 'org.freedesktop.portal.Settings.Read',
        'org.freedesktop.appearance', 'accent-color',
      ],
      { timeout: 2000 },
      (err, stdout) => {
        const channels = err ? [] : (stdout.match(/-?\d+(?:\.\d+)?(?:e-?\d+)?/gi) || []).map(Number);
        const valid = channels.length >= 3 && channels.slice(0, 3).every(c => c >= 0 && c <= 1);
        resolve(valid ? toHex(channels.slice(0, 3).map(c => c * 255)) : null);
      }
    );
  });

const refreshAccentColor = async () => {
  const next = await readAccentColor();
  if (next !== accentColor) {
    accentColor = next;
    dispatch('accent-color', accentColor);
  }
};

// --- IPC -------------------------------------------------------------------------------------------

const isFromMainWindow = event => mainWindow && event.sender === mainWindow.webContents;

ipcMain.handle('app:init', event => {
  if (!isFromMainWindow(event)) return null;
  const folds = getItem('folds');
  return {
    platform: process.platform,
    content: readContent(),
    fontSize: getItem('fontSize', 1),
    accentColor,
    folds: folds && Array.isArray(folds.folds) ? folds.folds : [],
    hideUpdateMessageFor: (getItem('hideUpdateMessage') || {}).version || null,
  };
});

ipcMain.on('content:write', (event, content) => {
  if (!isFromMainWindow(event) || typeof content !== 'string') return;
  try {
    fs.writeFileSync(contentFile, content, 'utf8');
  } catch (err) {
    console.error('Could not save content:', err);
  }
});

ipcMain.on('storage:set', (event, key, value) => {
  if (!isFromMainWindow(event) || !STORAGE_KEYS.has(key)) return;
  try {
    storage.setItem(key, value);
  } catch (err) {
    console.error(`Could not save setting "${key}":`, err);
  }
});

ipcMain.on('shell:open-releases', event => {
  if (isFromMainWindow(event)) shell.openExternal(RELEASES_URL);
});

ipcMain.on('app:ready', async event => {
  if (!isFromMainWindow(event) || !isSmokeTest) return;
  const screenshot = process.env.FROMSCRATCH_SMOKE_SCREENSHOT;
  if (screenshot) {
    // Best effort: capturing can fail on headless machines without a GPU (e.g. CI runners).
    try {
      await new Promise(resolve => setTimeout(resolve, 500)); // let fonts and layout settle
      const image = await mainWindow.webContents.capturePage();
      fs.writeFileSync(screenshot, image.toPNG());
    } catch (err) {
      console.warn('Could not capture screenshot:', err.message);
    }
  }
  console.log('FROMSCRATCH_SMOKE_TEST_OK');
  app.quit();
});

// --- Window ----------------------------------------------------------------------------------------

const dispatch = (action, payload) => {
  if (mainWindow) mainWindow.webContents.send('app:action', action, payload);
};

const toggleFullscreen = () => mainWindow && mainWindow.setFullScreen(!mainWindow.isFullScreen());

/**
 * App-level shortcuts are handled here (instead of through globalShortcut, which grabs keys
 * system wide) so they only work while FromScratch has focus. preventDefault() also stops the
 * matching menu accelerator from firing a second time.
 */
const handleShortcut = (event, input) => {
  if (input.type !== 'keyDown') return;
  const mod = isMac ? input.meta : input.control;
  const key = input.key.toLowerCase();
  let handled = true;

  if (mod && !input.alt && (key === '=' || key === '+')) dispatch('increase-font');
  else if (mod && !input.alt && !input.shift && key === '-') dispatch('decrease-font');
  else if (mod && !input.alt && !input.shift && key === '0') dispatch('reset-font');
  else if (mod && !input.alt && !input.shift && key === 'i') toggleTheme();
  else if (mod && !input.alt && !input.shift && key === 's') dispatch('save');
  else if (mod && !input.alt && !input.shift && key === 'w') app.quit();
  else if (mod && !input.alt && !input.shift && key === 'r' && !isDev) {
    // swallow reload in production
  } else if (input.key === 'F11') toggleFullscreen();
  else if (input.key === 'F1') dispatch('toggle-shortcuts');
  else if (input.key === 'Escape' && mainWindow.isFullScreen()) {
    mainWindow.setFullScreen(false);
    handled = false; // let CodeMirror clear its search as well
  } else handled = false;

  if (handled) event.preventDefault();
};

const loadWindowState = () => {
  const state = getItem('windowstate', {});
  return state && typeof state === 'object' ? state : {};
};

const createWindow = () => {
  const windowState = loadWindowState();
  const { bounds = {} } = windowState;
  nativeTheme.themeSource = theme;

  const windowSettings = {
    show: false,
    title: app.name,
    x: bounds.x,
    y: bounds.y,
    width: bounds.width || 550,
    height: bounds.height || 450,
    minWidth: 300,
    minHeight: 200,
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, '../preload/index.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false,
    },
  };

  if (isMac) {
    Object.assign(windowSettings, {
      titleBarStyle: 'hidden',
      // Inset like windows with a toolbar (Finder, Notes) instead of the cramped titlebar default.
      // The text inset (--text-inset) lines up with the left edge of the close button.
      trafficLightPosition: { x: 20, y: 20 },
      vibrancy: 'under-window',
      visualEffectState: 'active',
      backgroundColor: '#00000000',
    });
  } else {
    Object.assign(windowSettings, {
      icon: path.join(__dirname, '../renderer/icon.png'),
      backgroundColor: windowBackground(),
    });
  }

  mainWindow = new BrowserWindow(windowSettings);
  mainWindow.loadFile(path.join(__dirname, '../renderer/index.html'));

  mainWindow.once('ready-to-show', () => {
    if (windowState.isMaximized) mainWindow.maximize();
    if (!isSmokeTest) {
      mainWindow.show();
      mainWindow.focus();
      checkForUpdates();
    }
  });

  mainWindow.webContents.setVisualZoomLevelLimits(1, 1);
  mainWindow.webContents.on('before-input-event', handleShortcut);

  // Never navigate away from the editor or open new windows; send links to the browser instead.
  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    if (url.startsWith('https://')) shell.openExternal(url);
    return { action: 'deny' };
  });
  mainWindow.webContents.on('will-navigate', event => event.preventDefault());

  const storeWindowState = () => {
    if (!mainWindow || mainWindow.isDestroyed()) return;
    windowState.isMaximized = mainWindow.isMaximized();
    if (!windowState.isMaximized && !mainWindow.isFullScreen()) {
      windowState.bounds = mainWindow.getBounds();
    }
    try {
      storage.setItem('windowstate', windowState);
    } catch (err) {
      console.error('Could not save window state:', err);
    }
  };

  let storeTimer;
  ['resize', 'move'].forEach(e =>
    mainWindow.on(e, () => {
      clearTimeout(storeTimer);
      storeTimer = setTimeout(storeWindowState, 250);
    })
  );
  mainWindow.on('close', () => {
    clearTimeout(storeTimer);
    storeWindowState();
  });
  mainWindow.on('closed', () => {
    mainWindow = null;
  });

  if (isDev) {
    mainWindow.webContents.openDevTools({ mode: 'detach' });
    watchRendererForReload();
  }
};

const watchRendererForReload = () => {
  const dir = path.join(__dirname, '../renderer');
  let timer;
  fs.watch(dir, { recursive: true }, () => {
    clearTimeout(timer);
    timer = setTimeout(() => mainWindow && mainWindow.webContents.reloadIgnoringCache(), 150);
  });
};

// --- Updates ---------------------------------------------------------------------------------------

// Compares against the latest published (non-draft, non-prerelease) GitHub release, tagged e.g. "v1.5.1".
const checkForUpdates = async () => {
  try {
    const res = await net.fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
      headers: { Accept: 'application/vnd.github+json' },
    });
    if (!res.ok) return; // 404 until the first release is published
    const { tag_name: tag } = await res.json();
    const version = typeof tag === 'string' ? (tag.match(/^v?(\d+\.\d+\.\d+)$/) || [])[1] : null;
    if (version && compareVersions(version, APPVERSION) === 1) {
      latestVersion = version;
      dispatch('show-update-msg', latestVersion);
    }
  } catch (err) {
    console.error('Update check failed:', err.message);
  }
};

// --- Menu ------------------------------------------------------------------------------------------

const buildMenu = () => {
  const linkItems = [
    { label: isMac ? `About ${app.name}` : 'Website', click: () => shell.openExternal(REPO_URL) },
    { label: 'Support', click: () => shell.openExternal(`${REPO_URL}/issues`) },
    { label: `Check for updates (current: ${APPVERSION})`, click: () => shell.openExternal(RELEASES_URL) },
  ];

  const appMenu = {
    label: app.name,
    submenu: [
      ...linkItems,
      { type: 'separator' },
      ...(isMac ? [{ role: 'hide' }, { role: 'hideOthers' }, { role: 'unhide' }, { type: 'separator' }] : []),
      { role: 'quit', accelerator: 'CmdOrCtrl+Q' },
    ],
  };

  const editMenu = {
    label: 'Edit',
    submenu: [
      { role: 'undo' },
      { role: 'redo' },
      { type: 'separator' },
      { role: 'cut' },
      { role: 'copy' },
      { role: 'paste' },
      { role: 'selectAll' },
    ],
  };

  // Accelerators are shown for reference; the keys themselves are handled in handleShortcut().
  const viewMenu = {
    label: 'View',
    submenu: [
      { label: 'Toggle light/dark', accelerator: 'CmdOrCtrl+I', click: toggleTheme },
      {
        label: 'Appearance',
        submenu: [
          ['system', 'Follow system'],
          ['light', 'Light'],
          ['dark', 'Dark'],
        ].map(([value, label]) => ({
          label,
          type: 'radio',
          checked: theme === value,
          click: () => setTheme(value),
        })),
      },
      { type: 'separator' },
      { label: 'Increase font size', accelerator: 'CmdOrCtrl+Plus', click: () => dispatch('increase-font') },
      { label: 'Decrease font size', accelerator: 'CmdOrCtrl+-', click: () => dispatch('decrease-font') },
      { label: 'Reset font size', accelerator: 'CmdOrCtrl+0', click: () => dispatch('reset-font') },
      { type: 'separator' },
      { label: 'Toggle fullscreen', accelerator: 'F11', click: toggleFullscreen },
      { label: 'Show all shortcuts', accelerator: 'F1', click: () => dispatch('toggle-shortcuts') },
      ...(isDev ? [{ type: 'separator' }, { role: 'reload' }, { role: 'toggleDevTools' }] : []),
    ],
  };

  Menu.setApplicationMenu(Menu.buildFromTemplate(isMac ? [appMenu, editMenu, viewMenu] : [appMenu, viewMenu]));
};

// --- App lifecycle ---------------------------------------------------------------------------------

app.on('second-instance', () => {
  if (mainWindow) {
    if (mainWindow.isMinimized()) mainWindow.restore();
    mainWindow.focus();
  }
});

app.on('window-all-closed', () => app.quit());

app.whenReady().then(async () => {
  accentColor = await readAccentColor();
  buildMenu();
  createWindow();

  nativeTheme.on('updated', () => {
    // Linux paints this behind the page (e.g. while resizing); macOS stays transparent for vibrancy.
    if (mainWindow && !isMac) mainWindow.setBackgroundColor(windowBackground());
  });
  if (isMac) {
    systemPreferences.subscribeNotification('AppleColorPreferencesChangedNotification', refreshAccentColor);
  } else {
    // The portal has a change signal, but listening would need a long-running D-Bus client.
    // Accent colours are changed in another app, so re-reading on focus catches every change.
    app.on('browser-window-focus', refreshAccentColor);
  }

  if (isSmokeTest) {
    setTimeout(() => {
      console.error('FROMSCRATCH_SMOKE_TEST_TIMEOUT');
      app.exit(1);
    }, 30000);
  }
});
