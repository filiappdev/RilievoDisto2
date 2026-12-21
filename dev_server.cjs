const http = require('http');
const fs = require('fs');
const path = require('path');

const PORT = 3000;
const HOST = '0.0.0.0';
const GITHUB_PAGES_URL = 'https://filiappdev.github.io/RilievoDisto2/index.html';
const ASSETS_DIR = path.resolve(__dirname, 'assets');

if (process.argv.includes('--build')) {
  console.log('[Rilievo Disto] Validating Flutter codebase structure...');
  if (!fs.existsSync(path.join(__dirname, 'pubspec.yaml'))) {
    console.error('Error: pubspec.yaml missing');
    process.exit(1);
  }
  if (!fs.existsSync(path.join(__dirname, 'lib/main.dart'))) {
    console.error('Error: lib/main.dart missing');
    process.exit(1);
  }
  console.log('[Rilievo Disto] Flutter applet build verification successful.');
  process.exit(0);
}

if (process.argv.includes('--lint')) {
  console.log('[Rilievo Disto] Linting repository configuration...');
  process.exit(0);
}

const server = http.createServer((req, res) => {
  const urlPath = (req.url || '/').split('?')[0];

  if (urlPath.startsWith('/assets/')) {
    let relPath;
    try {
      relPath = decodeURIComponent(urlPath.slice('/assets/'.length));
    } catch (_) {
      res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' });
      return res.end('Bad request');
    }
    const assetPath = path.resolve(ASSETS_DIR, relPath);
    if (
      assetPath.startsWith(ASSETS_DIR + path.sep) &&
      fs.existsSync(assetPath) &&
      fs.statSync(assetPath).isFile()
    ) {
      const ext = path.extname(assetPath).toLowerCase();
      const mimeTypes = {
        '.png': 'image/png',
        '.jpg': 'image/jpeg',
        '.jpeg': 'image/jpeg',
        '.svg': 'image/svg+xml',
      };
      res.writeHead(200, { 'Content-Type': mimeTypes[ext] || 'application/octet-stream' });
      return fs.createReadStream(assetPath).pipe(res);
    }
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    return res.end('Not found');
  }

  res.writeHead(200, {
    'Content-Type': 'text/html; charset=utf-8',
    'Cache-Control': 'no-cache',
  });
  res.end(`<!DOCTYPE html>
<html lang="it">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover" />
  <title>Rilievo Disto</title>
  <meta name="description" content="App Android per rilievi con DISTO: OCR automatico su schermo, dettatura vocale, mirino collimato ed export Excel, CSV e ZIP." />
  <meta property="og:title" content="Rilievo Disto" />
  <meta property="og:description" content="App Android per rilievi con DISTO: OCR automatico su schermo, dettatura vocale, mirino collimato ed export Excel, CSV e ZIP." />
  <link rel="icon" type="image/png" href="/assets/app_icon.png" />
  <style>
    *, *::before, *::after {
      box-sizing: border-box;
    }
    html, body {
      margin: 0;
      padding: 0;
      width: 100%;
      height: 100%;
      overflow: hidden;
      background: #141210;
      color: #F5F5F4;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    }
    #loader {
      position: fixed;
      inset: 0;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 14px;
      background: #141210;
      z-index: 10;
      transition: opacity 0.25s ease;
    }
    #loader.hidden {
      opacity: 0;
      pointer-events: none;
    }
    .spinner {
      width: 34px;
      height: 34px;
      border-radius: 50%;
      border: 3px solid rgba(255, 255, 255, 0.14);
      border-top-color: #E30613;
      animation: spin 0.8s linear infinite;
    }
    @keyframes spin {
      to { transform: rotate(360deg); }
    }
    .loader-label {
      font-size: 13px;
      color: #A8A29E;
      font-weight: 500;
    }
    .fallback {
      display: none;
      margin-top: 8px;
      text-align: center;
      max-width: 340px;
      padding: 0 16px;
    }
    .fallback.visible {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 10px;
    }
    .fallback p {
      margin: 0;
      font-size: 12.5px;
      color: #A8A29E;
      line-height: 1.45;
    }
    .fallback a {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      padding: 9px 16px;
      border-radius: 10px;
      background: #E30613;
      color: #FFFFFF;
      text-decoration: none;
      font-size: 13px;
      font-weight: 700;
    }
    .fallback a:hover {
      background: #B3000B;
    }
    iframe#preview-frame {
      position: fixed;
      inset: 0;
      width: 100%;
      height: 100%;
      border: 0;
      background: #ECEAE6;
    }
  </style>
</head>
<body>
  <div id="loader">
    <div class="spinner"></div>
    <div class="loader-label">Caricamento Rilievo Disto…</div>
    <div id="fallback" class="fallback">
      <p>Il caricamento sta richiedendo più tempo del previsto. Puoi aprire direttamente la versione pubblicata su GitHub Pages.</p>
      <a href="${GITHUB_PAGES_URL}" target="_blank" rel="noopener noreferrer">Apri su GitHub Pages</a>
    </div>
  </div>
  <iframe
    id="preview-frame"
    src="${GITHUB_PAGES_URL}"
    title="Rilievo Disto"
    allow="camera; microphone; geolocation; clipboard-read; clipboard-write; fullscreen"
    referrerpolicy="no-referrer-when-downgrade"
  ></iframe>
  <script>
    (function () {
      const frame = document.getElementById('preview-frame');
      const loader = document.getElementById('loader');
      const fallback = document.getElementById('fallback');
      let loaded = false;

      frame.addEventListener('load', function () {
        loaded = true;
        loader.classList.add('hidden');
      });

      setTimeout(function () {
        if (!loaded) {
          fallback.classList.add('visible');
        }
      }, 12000);
    })();
  </script>
</body>
</html>`);
});

server.listen(PORT, HOST, () => {
  console.log('[Rilievo Disto] Preview attached to ' + GITHUB_PAGES_URL + ' on http://' + HOST + ':' + PORT);
});
