// Builds the home-screen version of GymMane into build/web.
//   node scripts/build_web.mjs [base path, default "/"]
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const base = process.argv[2] ?? '/';
if (!/^\/([A-Za-z0-9._-]+\/)*$/.test(base)) throw new Error('The base path must look like "/" or "/name/"');
const out = join(root, 'build', 'web');

rmSync(out, { recursive: true, force: true });
execFileSync('flutter', ['build', 'web', '--release', '--no-web-resources-cdn', '--pwa-strategy=none', '--no-wasm-dry-run', '--base-href', base], {
  cwd: root,
  stdio: 'inherit',
  shell: process.platform === 'win32',
  env: { ...process.env, MSYS_NO_PATHCONV: '1' },
});

const all = readdirSync(out, { recursive: true, withFileTypes: true })
  .filter((f) => f.isFile())
  .map((f) => relative(out, join(f.parentPath, f.name)).replaceAll('\\', '/'))
  .filter((p) => p !== 'sw.js' && !p.startsWith('.') && !/\.(symbols|map)$/.test(p) && p !== 'flutter_service_worker.js')
  .filter((p) => !p.startsWith('canvaskit/') || /^canvaskit\/(chromium\/)?canvaskit\.(js|wasm)$/.test(p))
  .sort();

const files = {};
for (const p of all) files[p] = createHash('sha256').update(readFileSync(join(out, p))).digest('hex').slice(0, 12);
const core = all.filter((p) => !p.startsWith('canvaskit/chromium/') && (!p.startsWith('assets/assets/') || p.startsWith('assets/assets/fonts/')));
const build = createHash('sha256').update(JSON.stringify(files)).digest('hex').slice(0, 12);

const swPath = join(out, 'sw.js');
let sw = readFileSync(swPath, 'utf8');
for (const [from, to] of [
  ["const BUILD = 'dev';", `const BUILD = '${build}';`],
  ['const FILES = {};', `const FILES = ${JSON.stringify(files)};`],
  ['const CORE = [];', `const CORE = ${JSON.stringify(core)};`],
]) {
  if (!sw.includes(from)) throw new Error(`sw.js: "${from}" not found`);
  sw = sw.replace(from, () => to);
}
writeFileSync(swPath, sw);

const size = (list) => (list.reduce((n, p) => n + readFileSync(join(out, p)).length, 0) / 1e6).toFixed(1);
console.log(`build ${build}: ${all.length} files, ${size(all)} MB; first start needs ${core.length} files, ${size(core)} MB`);
