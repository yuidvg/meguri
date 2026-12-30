import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { convertV4MiniflareOptions, Miniflare, Response as Reply } from 'miniflare'
import { build } from 'esbuild'

// 外部通信はすべて fixture に置き換える。workerd で DO、SQLite、ストリームを通る。
const calls = []
let mf
before(async () => {
  const bundle = await build({
    entryPoints: ['cloudflare/worker.ts'],
    bundle: true,
    format: 'esm',
    write: false,
    platform: 'browser',
    external: ['cloudflare:*'],
    loader: { '.txt': 'text' },
  })
  mf = new Miniflare(
    convertV4MiniflareOptions({
      workers: [
        {
          name: 'meguri',
          modules: true,
          script: bundle.outputFiles[0].text,
          compatibilityDate: '2026-12-01',
          durableObjects: {
            APP: { className: 'Meguri', useSQLite: true },
            HOST: { className: 'Site', useSQLite: true },
          },
          serviceBindings: {
            ASSETS: async (req) =>
              new Reply(req.headers.has('authorization') ? 'credential leaked' : 'asset'),
          },
          outboundService: async (req) => {
            const u = new URL(req.url)
            calls.push({ u, headers: req.headers, at: Date.now() })
            if (u.hostname === 'netmall.hardoff.co.jp')
              return new Reply(
                readFileSync(
                  'engine/test/fixtures/hardoff/' +
                    (u.pathname === '/search/' ? 'search' : 'item') +
                    '.html',
                ),
              )
            if (u.hostname === 'ec.geo-online.co.jp')
              return new Reply(readFileSync('engine/test/fixtures/geo/search.html'))
            return new Reply('', { status: 403 })
          },
        },
      ],
    }),
  )
})
after(async () => {
  await mf?.dispose()
})
const send = (path, body, method = body ? 'POST' : 'GET') =>
  mf.dispatchFetch('https://app.example/api/' + path, {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  })
test('パスワードなしで保存一覧を開ける', async () => {
  const res = await send('saved')
  assert.equal(res.status, 200)
  assert.equal(res.headers.get('WWW-Authenticate'), null)
  assert.deepEqual(await res.json(), [])
  assert.equal(calls.length, 0)
})
test('パスワードなしで画面を開ける', async () => {
  const res = await mf.dispatchFetch('https://app.example/')
  assert.equal(res.status, 200)
  assert.equal(res.headers.get('WWW-Authenticate'), null)
  assert.equal(await res.text(), 'asset')
  assert.match(res.headers.get('Cache-Control'), /no-store/)
  assert.equal(res.headers.get('Referrer-Policy'), 'no-referrer')
  assert.match(res.headers.get('Content-Security-Policy'), /frame-ancestors 'none'/)
})
test('ブラウザに残った認証情報を静的ファイルへ転送しない', async () => {
  const res = await mf.dispatchFetch('https://app.example/', {
    headers: { authorization: 'Basic abc' },
  })
  assert.equal(res.status, 200)
  assert.equal(await res.text(), 'asset')
})
test('別オリジン、フォーム経由、壊れた JSON は受け付けない', async () => {
  const raw = (extra) =>
    mf.dispatchFetch('https://app.example/api/plan', {
      method: 'POST',
      headers: extra,
      body: '{',
    })
  assert.equal((await raw({ origin: 'https://other.example' })).status, 403)
  assert.equal((await raw({ 'content-type': 'text/plain' })).status, 415)
  assert.equal((await raw({ 'content-type': 'application/json' })).status, 400)
})
test('入力上限と不正な JSON', async () => {
  assert.equal((await send('plan', 'あ'.repeat(301))).status, 400)
  assert.equal((await send('plan', 'a'.repeat(65536))).status, 413)
  assert.equal((await send('search', { terms: [] })).status, 400)
  assert.equal((await send('saved/abc')).status, 404)
  assert.equal((await send('saved', {})).status, 400)
  assert.equal((await send('conclude', { findings: [] })).status, 400)
  assert.equal(calls.length, 0)
})
test('計画 → ストリーム → 保存 → 一覧 → 開く → 削除', async () => {
  const asked = 'WH-1000XM5 中古 3万以下'
  const interpretation = await (await send('plan', asked)).json()
  const plan = interpretation.plan
  assert.equal(plan.market, 'UsedOnly')
  assert.equal(plan.maxPrice, 30000)
  const res = await send('search', plan)
  assert.equal(res.status, 200)
  const events = (await res.text()).trim().split('\n').map(JSON.parse)
  assert.equal(events[0].EvStarted.catalog, 97)
  assert.ok(events.at(-1).EvFinished)
  const changes = events.flatMap((e) => e.EvChanged ?? [])
  const findings = changes.flatMap((e) => e.upsert)
  assert.ok(findings.some((f) => f.checking === 'Confirmed' && f.site === 'hardoff'))
  assert.ok(findings.some((f) => f.site === 'geo' && f.name.includes('ワイヤレスイヤホン')))
  const coverage = changes.flatMap((e) => e.coverage)
  assert.ok(coverage.some((c) => c.status === 'Blocked'))
  assert.ok(calls.length > 10)
  for (const { u, headers } of calls) {
    assert.equal(headers.get('authorization'), null)
    assert.equal(u.protocol, 'https:')
  }
  const hardoff = calls.filter((c) => c.u.hostname === 'netmall.hardoff.co.jp')
  assert.equal(hardoff.length, 4)
  for (let i = 1; i < hardoff.length; i++) assert.ok(hardoff[i].at - hardoff[i - 1].at >= 1950)
  const count = calls.length
  const snapshot = {
    asked,
    interpretation,
    findings: [...findings, { ...findings[0], url: 'javascript:void(0)' }],
    coverage,
    tally: events.at(-1).EvFinished,
    conclusion: null,
  }
  for (const bad of [
    { findings: [{ url: 'https://example.org/' }] },
    { coverage: [null] },
    { tally: {} },
    { conclusion: { paragraphs: 4 } },
  ]) {
    assert.equal((await send('saved', { ...snapshot, ...bad })).status, 400)
  }
  assert.deepEqual(await (await send('saved')).json(), [])
  const save = await send('saved', snapshot)
  assert.equal(save.status, 200)
  const meta = await save.json()
  assert.equal(meta.count, findings.length)
  assert.deepEqual(await (await send('saved')).json(), [meta])
  const path = 'saved/' + meta.id
  const saved = await (await send(path)).json()
  assert.equal(saved.search.asked, asked)
  assert.deepEqual(saved.meta, meta)
  assert.deepEqual(await (await send(path, undefined, 'DELETE')).json(), [])
  assert.equal((await send(path)).status, 404)
  assert.equal(calls.length, count)
  const large = {
    ...snapshot,
    findings: Array.from({ length: 1200 }, (_, n) => ({
      ...findings[0],
      name: '日本語'.repeat(95),
      url: 'https://example.org/' + n,
    })),
  }
  const meta2 = await (await send('saved', large)).json()
  const restored = await (await send('saved/' + meta2.id)).json()
  assert.deepEqual(restored.search.findings, large.findings)
  assert.equal((await send('saved/' + meta2.id, undefined, 'DELETE')).status, 200)
  assert.equal((await send('saved', { ...large, asked: 'x'.repeat(4194304) })).status, 413)
})
