import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { randomBytes } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export async function configure(root) {
  const template = await readFile(path.join(root, '.env.example'), 'utf8');
  const content = template.replace(/^DASHBOARD_PASSWORD=.*$/m, `DASHBOARD_PASSWORD=${randomBytes(24).toString('base64url')}`);
  let created = false;
  try { await writeFile(path.join(root, '.env'), content, { flag: 'wx', mode: 0o600 }); created = true; }
  catch (error) { if (error.code !== 'EEXIST') throw error; }
  await mkdir(path.join(root, '.data'), { recursive: true });
  return { created };
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
  const result = await configure(root);
  console.log(result.created ? 'Created .env with a unique local workspace password.' : 'Kept your existing .env configuration.');
  console.log('Configuration ready. Run start.cmd or npm start to open HomeGuard.');
}
