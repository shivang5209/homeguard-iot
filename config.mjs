import { existsSync } from 'node:fs';
import { loadEnvFile } from 'node:process';
import path from 'node:path';

export function loadConfiguration(root) {
  const envFile = path.join(root, '.env');
  if (existsSync(envFile)) loadEnvFile(envFile);
  const host = process.env.HOST || '127.0.0.1';
  const rawPort = process.env.PORT || '3000';
  if (!/^\d+$/.test(rawPort) || Number(rawPort) < 1 || Number(rawPort) > 65535) {
    throw new Error('PORT must be a whole number between 1 and 65535. Check .env or your terminal environment.');
  }
  return { host, port: Number(rawPort), password: process.env.DASHBOARD_PASSWORD || undefined };
}
