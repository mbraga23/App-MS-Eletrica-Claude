import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { resolve, extname, sep } from 'node:path';
import { spawn } from 'node:child_process';

const root = fileURLToPath(new URL('./build/web/', import.meta.url));
// Porta fixa: os dados salvos no navegador pertencem a este endereço.
const port = 28418;
const home = 'http://127.0.0.1:' + port;
const types = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript',
  '.wasm': 'application/wasm', '.json': 'application/json', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.css': 'text/css',
  '.woff2': 'font/woff2',
};
function openBrowser(){
  if (process.argv.includes('--abrir') && process.platform === 'win32') {
    spawn('explorer.exe', [home + '/'], {windowsHide:true, detached:true, stdio:'ignore'}).unref();
  }
}
// Endereço e chave pública da nuvem, para a tela que autoriza o Claude.
async function sendCloudAddress(res) {
  const c = JSON.parse(await readFile(new URL('./config.local.json', import.meta.url), 'utf8'));
  if (!c.MS_CLOUD_URL || !c.MS_CLOUD_KEY) throw Error();
  res.writeHead(200, {'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff'});
  res.end(JSON.stringify({url: c.MS_CLOUD_URL, key: c.MS_CLOUD_KEY}));
}
const server = createServer(async (req,res) => {
  try {
    if (req.headers.host !== '127.0.0.1:' + port || !['GET','HEAD'].includes(req.method)) throw Error();
    const path = decodeURIComponent(new URL(req.url, home).pathname);
    if (path === '/oauth/config.json') return await sendCloudAddress(res);
    const consent = path === '/oauth/consent';
    const target = consent
      ? fileURLToPath(new URL('./nuvem/autorizar.html', import.meta.url))
      : resolve(root, '.' + (path === '/' ? '/index.html' : path));
    if (!consent && (!target.startsWith(root) || target.slice(root.length).split(sep).some(p=>p.startsWith('.')))) throw Error();
    const body = await readFile(target);
    res.writeHead(200, {
      'Content-Type': types[extname(target)] || 'application/octet-stream',
      'Cache-Control': 'no-cache', 'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY', 'X-App':'EletroDimensiona2',
    });
    res.end(body);
  } catch {
    res.writeHead(404).end();
  }
});
server.on('error', async error=>{
  if (error.code !== 'EADDRINUSE') throw error;
  // Já aberto: só mostra a janela. Se for outro programa, explica.
  const other = await fetch(home, {method:'HEAD', signal: AbortSignal.timeout(3000)}).catch(()=>null);
  if (other?.headers.get('X-App') === 'EletroDimensiona2') return openBrowser();
  console.error('\nOutro programa esta usando o endereco ' + home + '.\nFeche esse programa, ou reinicie o PC, e abra o MS Eletrica de novo.\nSeus dados continuam salvos.\n');
  process.exitCode = 1;
});
server.listen(port,'127.0.0.1',()=>{console.log('MS Eletrica ' + home + '/');openBrowser()});
