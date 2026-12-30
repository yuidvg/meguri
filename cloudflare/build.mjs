// 静的ファイルだけを公開する。fixture、開発用ファイルや .env は含めない。
import { mkdirSync, copyFileSync, readFileSync, writeFileSync, rmSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
const cwd = 'web/frontend'
rmSync('cloudflare/dist', { recursive: true, force: true })
mkdirSync('cloudflare/dist', { recursive: true })
const index = readFileSync(cwd + '/static/index.html', 'utf8').replace(
  '<html ',
  '<html data-cloudflare ',
)
writeFileSync('cloudflare/dist/index.html', index)
for (const file of ['app.js', 'site.css'])
  copyFileSync(cwd + '/static/' + file, 'cloudflare/dist/' + file)
execFileSync(
  'elm',
  ['make', 'src/Main.elm', '--optimize', '--output=../../cloudflare/dist/main.js'],
  { cwd, stdio: 'inherit' },
)
