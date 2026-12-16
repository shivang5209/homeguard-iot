import { cp, mkdir, mkdtemp, rm, readFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const tempRoot = path.resolve(os.tmpdir());
const staging = await mkdtemp(path.join(tempRoot, 'homeguard-package-'));
const relative = path.relative(tempRoot, staging);
if (relative.startsWith('..') || path.isAbsolute(relative) || !path.basename(staging).startsWith('homeguard-package-')) throw new Error('Unexpected staging directory');
const manifest = JSON.parse(await readFile(path.join(root, 'package.json'), 'utf8'));
const output = path.join(root, 'dist', `homeguard-${manifest.version}-source.zip`);
try {
  const sourceDir = path.join(staging, 'homeguard');
  await mkdir(sourceDir);
  // Explicit allowlist: local settings, saved data, Git history and credentials
  // never enter the distribution, even if ignored files exist in the checkout.
  for (const file of ['public', 'scripts', 'test', '.github', '.env.example', '.gitignore', 'package.json', 'package-lock.json', 'server.mjs', 'config.mjs', 'README.md', 'REQUIREMENTS.md', 'SETUP.md', 'setup.cmd', 'start.cmd', 'start-flutter.cmd', 'run-phone.cmd', 'test.cmd']) {
    await cp(path.join(root, file), path.join(sourceDir, file), { recursive: true });
  }
  const flutterRoot = path.join(root, 'flutter_app');
  await cp(flutterRoot, path.join(sourceDir, 'flutter_app'), {
    recursive: true,
    filter: source => {
      const parts = path.relative(flutterRoot, source).split(path.sep);
      const name = path.basename(source);
      return !parts.some(part => ['.dart_tool', 'build', '.idea', '.gradle', '.git'].includes(part))
        && !['local.properties', 'key.properties', 'google-services.json', 'firebase_options.dart', '.env'].includes(name)
        && !name.startsWith('.flutter-plugins') && !/\.(jks|keystore|iml|pem|key)$/.test(name);
    }
  });
  await mkdir(path.join(root, 'dist'), { recursive: true });
  const stagedZip = path.join(staging, 'homeguard.zip');
  execFileSync('powershell.exe', ['-NoLogo', '-NoProfile', '-Command', "$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::CreateFromDirectory($env:HOMEGUARD_PACKAGE_SOURCE, $env:HOMEGUARD_PACKAGE_OUTPUT, [System.IO.Compression.CompressionLevel]::Optimal, $true)"], {
    env: { ...process.env, HOMEGUARD_PACKAGE_SOURCE: sourceDir, HOMEGUARD_PACKAGE_OUTPUT: stagedZip }, stdio: 'inherit'
  });
  await cp(stagedZip, output);
  console.log(`Source distribution created: ${output}`);
} finally { await rm(staging, { recursive: true, force: true }); }
