// Gera a versão do site em build/site. Nada é publicado por este comando.
// O site é público: leva só o endereço e a chave publicável da nuvem, nunca os
// percentuais internos de config.local.json.
import { spawnSync } from 'node:child_process';
import { mkdtemp, readFile, readdir, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('..', import.meta.url));
const out = join(root, 'build', 'site');
const config = JSON.parse(await readFile(join(root, 'config.local.json'), 'utf8'));
const { MS_CLOUD_URL: url, MS_CLOUD_KEY: key } = config;
if (!/^https:\/\/[\w.-]+$/.test(url ?? '')) throw Error('Falta MS_CLOUD_URL em config.local.json.');
if (!key?.startsWith('sb_publishable_')) throw Error('MS_CLOUD_KEY precisa ser a chave publicável.');

const temp = await mkdtemp(join(tmpdir(), 'ms-site-'));
try {
  const defines = join(temp, 'site.json');
  await writeFile(defines, JSON.stringify({ MS_SITE: true, MS_CLOUD_URL: url, MS_CLOUD_KEY: key }));
  const built = spawnSync('flutter', [
    'build', 'web', '--release', '--no-web-resources-cdn',
    '--output', out, `--dart-define-from-file=${defines}`,
  ], { cwd: root, stdio: 'inherit', shell: process.platform === 'win32' });
  if (built.status !== 0) throw Error('Falha ao compilar o site.');
} finally {
  await rm(temp, { recursive: true, force: true });
}

const policy = [
  "default-src 'self'",
  // O CanvasKit é WebAssembly; 'unsafe-eval' continua proibido.
  "script-src 'self' 'wasm-unsafe-eval'",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob:",
  "font-src 'self' data:",
  `connect-src 'self' blob: data: ${url}`,
  "worker-src 'self' blob:",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
].join('; ');
await writeFile(join(out, '_headers'), `/*
  Content-Security-Policy: ${policy}
  Strict-Transport-Security: max-age=31536000
  X-Content-Type-Options: nosniff
  X-Frame-Options: DENY
  Referrer-Policy: no-referrer
  Permissions-Policy: geolocation=(), microphone=(), payment=(), usb=()
  X-Robots-Tag: noindex, nofollow
  Cache-Control: no-cache
`);
await writeFile(join(out, 'robots.txt'), 'User-agent: *\nDisallow: /\n');

// Limite do Cloudflare Pages: 25 MiB por arquivo.
for (const name of await readdir(out, { recursive: true })) {
  const size = (await stat(join(out, name))).size;
  if (size > 25 * 1024 * 1024) throw Error(`${name} é grande demais para publicar.`);
  if (/config.*\.json$|\.map$|^\.env/.test(name)) throw Error(`${name} não pode ir para o site.`);
}
console.log('Site pronto em build/site. Nada foi publicado.');
