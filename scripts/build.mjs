// Bundles main, preload and renderer with esbuild (Sass via the `sass` package).
//   node scripts/build.mjs            production build into dist/
//   node scripts/build.mjs --dev      development build (sourcemaps, NODE_ENV=development)
//   --watch                           rebuild on change
//   --run                             start Electron after the first build
import { spawn } from 'node:child_process';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as esbuild from 'esbuild';
import * as sass from 'sass';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const args = new Set(process.argv.slice(2));
const dev = args.has('--dev');
const watch = args.has('--watch');
const run = args.has('--run');
const outdir = path.join(root, 'dist');
const mode = dev ? 'development' : 'production';

const sassPlugin = {
  name: 'sass',
  setup(build) {
    build.onLoad({ filter: /\.scss$/ }, async ({ path: file }) => {
      const result = await sass.compileAsync(file, { style: dev ? 'expanded' : 'compressed' });
      return {
        contents: result.css,
        loader: 'css',
        resolveDir: path.dirname(file),
        watchFiles: result.loadedUrls.filter(u => u.protocol === 'file:').map(u => fileURLToPath(u)),
      };
    });
  },
};

const common = {
  bundle: true,
  sourcemap: dev ? 'linked' : false,
  minify: !dev,
  logLevel: 'info',
  define: { 'process.env.NODE_ENV': JSON.stringify(mode) },
};

// Keep in sync with the Electron major version in package.json (Electron 45 ships Node 24 / Chromium 144).
const configs = [
  {
    ...common,
    entryPoints: [path.join(root, 'src/main/index.js')],
    outfile: path.join(outdir, 'main/index.js'),
    platform: 'node',
    target: 'node24',
    format: 'cjs',
    external: ['electron'],
    // NODE_ENV is read at runtime in main so `npm run dev` and packaged builds can share one bundle format.
    define: {},
  },
  {
    ...common,
    entryPoints: [path.join(root, 'src/preload/index.js')],
    outfile: path.join(outdir, 'preload/index.js'),
    platform: 'node',
    target: 'node24',
    format: 'cjs',
    external: ['electron'],
  },
  {
    ...common,
    entryPoints: [path.join(root, 'src/renderer/index.jsx')],
    outdir: path.join(outdir, 'renderer'),
    platform: 'browser',
    target: 'chrome144',
    format: 'iife',
    jsx: 'automatic',
    loader: { '.otf': 'file' },
    assetNames: 'assets/[name]-[hash]',
    plugins: [sassPlugin],
  },
];

await fs.rm(outdir, { recursive: true, force: true });
await fs.mkdir(path.join(outdir, 'renderer'), { recursive: true });
await fs.copyFile(path.join(root, 'src/renderer/index.html'), path.join(outdir, 'renderer/index.html'));
await fs.copyFile(path.join(root, 'resources/icon.png'), path.join(outdir, 'renderer/icon.png'));

if (watch) {
  const contexts = await Promise.all(configs.map(c => esbuild.context(c)));
  await Promise.all(contexts.map(c => c.rebuild()));
  await Promise.all(contexts.map(c => c.watch()));
} else {
  await Promise.all(configs.map(c => esbuild.build(c)));
}

if (run) {
  const electron = (await import('electron')).default;
  const child = spawn(electron, ['.'], {
    cwd: root,
    stdio: 'inherit',
    env: { ...process.env, NODE_ENV: mode },
  });
  child.on('exit', code => process.exit(code ?? 0));
}
