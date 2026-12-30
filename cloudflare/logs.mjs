// 手元で実行する。Worker には含めない。
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

export async function logs(
  { account_id, script_tag, api_token },
  uuid,
  send = fetch,
  write = console.log,
) {
  if (!api_token) throw Error('先に nix run .#set-token でトークンを登録してください')
  if (![account_id, script_tag].every((s) => /^[a-f0-9]{32}$/i.test(s)))
    throw Error('Cloudflare の識別子が不正です')
  async function get(path) {
    const res = await send(
      'https://api.cloudflare.com/client/v4/accounts/' + account_id + '/builds/' + path,
      {
        headers: { Authorization: 'Bearer ' + api_token },
        redirect: 'error',
        signal: AbortSignal.timeout(20000),
      },
    )
    if (!res.ok) throw Error('Cloudflare HTTP ' + res.status)
    const data = await res.json()
    if (!data.success) throw Error('ビルド情報を取得できません')
    return data.result
  }
  if (!uuid) {
    const builds = await get('workers/' + script_tag + '/builds')
    uuid = builds.sort((a, b) => Date.parse(b.created_on) - Date.parse(a.created_on))[0]?.build_uuid
    if (!uuid) throw Error('ビルドがありません')
  }
  if (!/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(uuid))
    throw Error('ビルド UUID が不正です')
  const seen = new Set()
  let cursor = ''
  do {
    if (seen.has(cursor)) throw Error('ビルドログのページが重複しました')
    seen.add(cursor)
    const result = await get(
      'builds/' + uuid + '/logs' + (cursor ? '?cursor=' + encodeURIComponent(cursor) : ''),
    )
    if (result.lines.length === 0) break
    for (const line of result.lines) {
      const text = Array.isArray(line) ? line.join(' ') : String(line)
      write(text.replaceAll(api_token, '[REDACTED]').replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f]/g, ''))
    }
    cursor = result.cursor
  } while (cursor)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const json = execFileSync(
      'sops',
      ['decrypt', '--output-type', 'json', 'secrets/cloudflare.enc.yaml'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] },
    )
    const { account_id } = JSON.parse(readFileSync('wrangler.jsonc', 'utf8'))
    await logs({ ...JSON.parse(json), account_id }, process.argv[2])
  } catch (e) {
    console.error(e instanceof SyntaxError ? 'Wrangler または SOPS の設定を読めません' : e.message)
    process.exitCode = 1
  }
}
