import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const workerDir = path.join(repoRoot, 'cloudflare', 'kelivo-cloud');
const tmpDir = path.join(workerDir, '.tmp-publish');
const bucket = 'updates-telebotkit';

function fail(message) {
  console.error(`错误：${message}`);
  process.exit(1);
}

function parseArgs(argv) {
  let apk = null;
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--apk') {
      apk = argv[++i];
    } else if (arg.startsWith('--apk=')) {
      apk = arg.slice('--apk='.length);
    } else if (!arg.startsWith('-') && apk === null) {
      apk = arg;
    } else {
      fail(`未知参数：${arg}`);
    }
  }
  if (!apk) fail('用法：node tool/publish_update.mjs --apk <Kelivo_android_..._arm64-v8a.apk>');
  return { apk: path.resolve(apk) };
}

function readVersion() {
  const pubspec = fs.readFileSync(path.join(repoRoot, 'pubspec.yaml'), 'utf8');
  const match = pubspec.match(/^version:\s*(\d+(?:\.\d+){1,2})\+(\d+)\s*$/m);
  if (!match) fail('无法从 pubspec.yaml 读取 version: X.Y.Z+build');
  return { version: match[1], build: Number(match[2]) };
}

function readNotes() {
  const changelog = fs.readFileSync(path.join(repoRoot, 'CHANGELOG.md'), 'utf8');
  const lines = changelog.split(/\r?\n/);
  const sections = [];
  let started = false;
  let current = null;
  for (const line of lines) {
    if (/^## \[/.test(line)) {
      if (started) break;
      started = true;
      continue;
    }
    if (!started) continue;
    if (/^---\s*$/.test(line)) break;
    const heading = line.match(/^###\s+(.+?)\s*$/);
    if (heading) {
      const title = heading[1];
      if (title === '规划中') {
        current = null;
        continue;
      }
      current = { title, items: [] };
      sections.push(current);
      continue;
    }
    const item = line.match(/^-\s+(.+?)\s*$/);
    if (current && item && item[1]) current.items.push(item[1]);
  }
  const result = sections.filter((section) => section.items.length > 0);
  return result.length > 0
    ? result
    : [{ title: null, items: ['更新内容见 CHANGELOG.md'] }];
}

function runWrangler(args) {
  const binary = path.join(
    workerDir,
    'node_modules',
    '.bin',
    process.platform === 'win32' ? 'wrangler.cmd' : 'wrangler',
  );
  if (!fs.existsSync(binary)) {
    fail('缺少 wrangler，请先在 cloudflare/kelivo-cloud 运行 npm install');
  }
  const result = spawnSync(binary, args, {
    cwd: workerDir,
    stdio: 'inherit',
    shell: process.platform === 'win32',
  });
  if (result.status !== 0) fail(`wrangler 执行失败（退出码 ${result.status}）`);
}

const { apk } = parseArgs(process.argv.slice(2));
if (!fs.existsSync(apk)) fail(`找不到 APK：${apk}`);
const { version, build } = readVersion();
const filename = `Kelivo_android_${version}+${build}_arm64-v8a.apk`;
const apkKey = `kelivo/dl/v${version}/${filename}`;
const manifest = {
  version,
  build,
  date: new Date().toISOString(),
  notes: {
    zh: readNotes(),
    en: readNotes(),
  },
};

console.log(`上传 APK：${apk} -> ${bucket}/${apkKey}`);
runWrangler([
  'r2',
  'object',
  'put',
  `${bucket}/${apkKey}`,
  '--file',
  apk,
  '--remote',
  '--content-type',
  'application/vnd.android.package-archive',
  '--cache-control',
  'public, max-age=31536000, immutable',
]);

fs.mkdirSync(tmpDir, { recursive: true });
const manifestPath = path.join(tmpDir, 'release.json');
try {
  fs.writeFileSync(manifestPath, `${JSON.stringify(manifest, null, 2)}\n`, 'utf8');
  console.log(`上传版本清单：${bucket}/kelivo/release.json（${version}+${build}）`);
  runWrangler([
    'r2',
    'object',
    'put',
    `${bucket}/kelivo/release.json`,
    '--file',
    manifestPath,
    '--remote',
    '--content-type',
    'application/json',
    '--cache-control',
    'no-cache',
  ]);
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}

console.log('发布完成：');
console.log(`  清单：https://updates.telebotkit.cc/kelivo/release.json`);
console.log(`  安装包：https://updates.telebotkit.cc/kelivo/dl/v${version}/${filename}`);
