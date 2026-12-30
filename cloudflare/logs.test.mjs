import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { logs } from './logs.mjs'
const config = {
  account_id: '1'.repeat(32),
  script_tag: '2'.repeat(32),
  api_token: 'dummy-token',
}
const id = '11111111-1111-1111-1111-111111111111'

test('アカウント ID は Wrangler から読み、SOPS に二重管理しない', () => {
  const config = JSON.parse(readFileSync('wrangler.jsonc', 'utf8'))
  assert.match(config.account_id, /^[a-f0-9]{32}$/)
  assert.doesNotMatch(readFileSync('secrets/cloudflare.enc.yaml', 'utf8'), /^account_id:/m)
})
test('SOPS ファイルの各設定値は暗号文だけ', () => {
  const yaml = readFileSync('secrets/cloudflare.enc.yaml', 'utf8')
  assert.match(yaml, /^script_tag: ENC\[/m)
  assert.match(yaml, /BEGIN AGE ENCRYPTED FILE/)
  assert.doesNotMatch(yaml, /AGE-SECRET-KEY-/)
  for (const line of yaml.split('\n')) {
    if (line && !line.startsWith(' ') && line !== 'sops:')
      assert.match(line, /^\w+: ENC\[AES256_GCM,.*\]$/)
  }
})
test('最新ビルドを選び、続きも読み、認証情報を伏せる', async () => {
  const paths = [],
    output = []
  const results = [
    [
      { created_on: '2025-01-01', build_uuid: 'old' },
      { created_on: '2026-01-01', build_uuid: id },
    ],
    { lines: [[1, 'dummy-token']], cursor: '+/' },
    { lines: [[2, 'done']] },
  ]
  await logs(
    config,
    undefined,
    async (url, opts) => {
      assert.equal(opts.redirect, 'error')
      assert.equal(opts.headers.Authorization, 'Bearer dummy-token')
      assert.equal(new URL(url).origin, 'https://api.cloudflare.com')
      paths.push(url)
      return Response.json({ success: true, result: results.shift() })
    },
    (line) => output.push(line),
  )
  assert.ok(paths[0].endsWith('/workers/' + config.script_tag + '/builds'))
  assert.ok(paths[2].endsWith('/' + id + '/logs?cursor=%2B%2F'))
  assert.deepEqual(output, ['1 [REDACTED]', '2 done'])
})
test('トークン未設定や不正な ID では通信せず、権限エラーを区別する', async () => {
  const deny = () => Response.json({}, { status: 403 })
  await assert.rejects(logs({}, id, deny), /set-token/)
  await assert.rejects(logs(config, '../x', deny), /UUID/)
  await assert.rejects(logs(config, id, deny), /403/)
})
test('最終ページが同じカーソルで空の応答を返したら終了する', async () => {
  const pages = [
    { lines: [[1, 'done']], cursor: 'end', truncated: false },
    { lines: [], cursor: 'end', truncated: false },
  ]
  const output = []
  await logs(
    config,
    id,
    () => Response.json({ success: true, result: pages.shift() }),
    (line) => output.push(line),
  )
  assert.deepEqual(output, ['1 done'])
})
test('中身のあるページでカーソルが循環したら停止する', async () => {
  const page = { lines: [[1, 'again']], cursor: 'loop', truncated: true }
  await assert.rejects(
    logs(
      config,
      id,
      () => Response.json({ success: true, result: page }),
      () => {},
    ),
    /重複/,
  )
})
test('プレビューでも同じ名前で AI と独立した Durable Objects を使う', () => {
  const config = JSON.parse(readFileSync('wrangler.jsonc', 'utf8'))
  assert.deepEqual(config.previews.ai, config.ai)
  assert.deepEqual(config.previews.durable_objects, config.durable_objects)
  for (const binding of config.previews.durable_objects.bindings) {
    assert.equal(binding.script_name, undefined)
    assert.ok(config.migrations.some((m) => m.new_sqlite_classes.includes(binding.class_name)))
  }
})
