// Starts the built app with a throwaway data directory and waits until the renderer reports that
// the editor is mounted. Used in CI on macOS and Linux (under xvfb).
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import electron from 'electron';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fromscratch-smoke-'));
const extraArgs = process.platform === 'linux' && process.env.CI ? ['--no-sandbox'] : [];

const child = spawn(electron, ['.', ...extraArgs, '--portable', dataDir], {
  cwd: root,
  env: { ...process.env, FROMSCRATCH_SMOKE_TEST: '1', NODE_ENV: 'production' },
  stdio: ['ignore', 'pipe', 'pipe'],
});

let output = '';
child.stdout.on('data', d => {
  output += d;
  process.stdout.write(d);
});
child.stderr.on('data', d => {
  output += d;
  process.stderr.write(d);
});

child.on('exit', code => {
  fs.rmSync(dataDir, { recursive: true, force: true });
  if (code === 0 && output.includes('FROMSCRATCH_SMOKE_TEST_OK')) {
    console.log('Smoke test passed.');
    process.exit(0);
  }
  console.error(`Smoke test failed (exit code ${code}).`);
  process.exit(1);
});
