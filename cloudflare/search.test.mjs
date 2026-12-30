import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { channels } from './core.ts'
import { search, attempt } from './search.ts'
const plan = {
  terms: ['WH-1000XM5'],
  market: 'UsedOnly',
  has: [],
  lacks: [],
  minPrice: null,
  maxPrice: null,
  smart: null,
}
const selected = (...ids) => channels.filter((c) => ids.includes(c.id))
const fixture = (file) => readFileSync('engine/test/fixtures/' + file + '.html')
const reply = (body) => new Response(body)
async function collect(sites, fetcher, p = plan) {
  const events = []
  await search(
    p,
    selected(...sites),
    async (job) => attempt(job, fetcher),
    (ev) => events.push(ev),
    new AbortController().signal,
  )
  assert.ok(events[0].EvStarted)
  assert.ok(events.at(-1).EvFinished)
  return events
}
test('一覧 → 個別 → 終了。確認済みは個別ページからだけ', async () => {
  const events = await collect(['hardoff'], (u) =>
    reply(fixture('hardoff/' + (u.includes('/search/') ? 'search' : 'item'))),
  )
  const changes = events.flatMap((e) => e.EvChanged ?? [])
  assert.equal(changes[0].coverage[0].found, 3)
  assert.equal(changes[0].upsert.length, 3)
  assert.ok(changes[0].upsert.every((f) => f.checking !== 'Confirmed'))
  assert.ok(
    changes
      .slice(1)
      .some((e) => e.upsert.some((f) => f.checking === 'Confirmed' && f.priceIncl === 8800)),
  )
  assert.equal(events.at(-1).EvFinished.readDone, 3)
})
test('1つの販路がブロックされても、ほかの販路では検索を続ける', async () => {
  let hits = 0
  const events = await collect(
    ['rakuten', 'hardoff'],
    (u) => {
      if (u.includes('rakuten.co.jp')) {
        hits++
        return new Response('', { status: 403 })
      }
      return reply(fixture('hardoff/search'))
    },
    { ...plan, market: 'AnyMarket' },
  )
  assert.equal(hits, 1)
  const rows = events.flatMap((e) => e.EvChanged?.coverage ?? [])
  assert.equal(rows.filter((c) => c.status === 'Blocked').length, 2)
  assert.equal(rows.find((c) => c.site === 'hardoff').status, 'Found')
})
test('価格条件は個別ページで再適用', async () => {
  const events = await collect(
    ['hardoff'],
    (u) =>
      reply(
        fixture(u.includes('search') ? 'hardoff/search' : 'hardoff/item')
          .toString()
          .replaceAll('8,800', '98,800'),
      ),
    { ...plan, maxPrice: 30000 },
  )
  assert.ok(events.flatMap((e) => e.EvChanged?.remove ?? []).length > 0)
})
test('0件と解析失敗を混同しない', async () => {
  const events = await collect(['rakuten', 'yahoo-shopping'], (u) =>
    reply(u.includes('yahoo') ? fixture('yahoo-shopping/zero') : '<div>unknown</div>'),
  )
  const rows = events.flatMap((e) => e.EvChanged?.coverage ?? [])
  assert.equal(rows.find((c) => c.site === 'yahoo-shopping').status, 'Zero')
  assert.notEqual(rows.find((c) => c.site === 'rakuten').status, 'Zero')
})
test('転送先を自動取得しない。プライベートな情報を送らない', async () => {
  const events = await collect(['rakuma'], (_url, init) => {
    assert.equal(init.redirect, 'manual')
    assert.equal(new Headers(init.headers).has('cookie'), false)
    return Response.redirect('http://localhost/', 302)
  })
  assert.equal(events[1].EvChanged.coverage[0].status, 'Failed')
})

test('同じホストの別の販路にもブロックを引き継ぐ', async () => {
  let n = 0
  const events = await collect(['rakuten', '2ndstreet-rakuten'], () => {
    n++
    return new Response('', { status: 429 })
  })
  assert.equal(n, 1)
  assert.deepEqual(
    events.flatMap((e) => e.EvChanged?.coverage ?? []).map((c) => c.status),
    ['Blocked', 'Blocked'],
  )
})
test('同一 URL は1度だけ読み、条件外になったら次の語でも復活しない', async () => {
  let items = 0
  const events = await collect(
    ['hardoff'],
    (u) => {
      if (u.includes('search')) return reply(fixture('hardoff/search'))
      items++
      return reply(fixture('hardoff/item').toString().replaceAll('8,800', '98,800'))
    },
    { ...plan, terms: ['XM5', 'Sony'], maxPrice: 30000 },
  )
  assert.ok(items > 0)
  assert.equal(events.flatMap((e) => e.EvChanged?.remove ?? []).length, items)
  assert.equal(
    events.flatMap((e) => e.EvChanged?.upsert ?? []).filter((f) => f.checking === 'NotRead').length,
    items,
  )
})
test('予算と商品名を適用してから個別ページを選び、1販路・市場に最大3件', async () => {
  const calls = []
  const events = []
  await search(
    { ...plan, terms: ['a', 'b'], has: ['XM'], minPrice: 100, smart: 'XM5' },
    selected('hardoff'),
    async (job) => {
      if (job.role === 'item') {
        calls.push(job.url)
        return { status: 'Failed', why: '失敗' }
      }
      return {
        listed: {
          zero: false,
          follow: [],
          offers: [
            ['XM', 400],
            ['XM', 300],
            ['XM', 200],
            ['XM', 100],
            ['XM', 20],
            ['XM 箱のみ', 150],
            ['別物', 150],
          ].map(([name, priceIncl], i) => ({
            name,
            priceIncl,
            url:
              'https://netmall.hardoff.co.jp/product/' +
              (job.term === 'a' ? 10000 + i : 20000 + i) +
              '/',
          })),
        },
      }
    },
    (e) => events.push(e),
    new AbortController().signal,
  )
  assert.deepEqual(
    calls.map((s) => s.split('/')[4]),
    ['10003', '20003', '10002'],
  )
  assert.equal(events.at(-1).EvFinished.accepted, 8)
})
test('中止後の検索は次のページを要求しない', async () => {
  const controller = new AbortController(),
    events = []
  let n = 0
  await search(
    plan,
    selected('hardoff'),
    async () => {
      n++
      controller.abort()
      return { listed: { offers: [], zero: false, follow: ['https://example.com/more'] } }
    },
    (e) => events.push(e),
    controller.signal,
  )
  assert.equal(n, 1)
  assert.equal(events.length, 1)
})
test('時間切れや不正な URL は取得しない', async () => {
  const c = selected('hardoff')[0]
  let n = 0
  const check = (url, deadline, role) =>
    attempt({ site: c.id, url, term: 'XM5', role, deadline }, async () => {
      n++
      return reply('')
    })
  assert.equal((await check(c.used.replace('{q}', 'XM5'), 0, 'list')).status, 'TimedOut')
  for (const u of [
    'https://other.example/product/100/',
    'https://netmall.hardoff.co.jp@other.example/product/100/',
    'http://127.0.0.1/',
  ])
    assert.equal((await check(u, Date.now() + 1000, 'item')).status, 'Failed')
  assert.equal(n, 0)
})
test('Shopify の検索語は JSON 文字列として渡す', async () => {
  const term = '椅子 " }\n{'
  const c = selected('francfranc')[0]
  let sent
  const result = await attempt(
    { site: c.id, role: 'list', url: c.new, term, deadline: Date.now() + 1000 },
    (_u, init) => {
      sent = init
      return Response.json({ data: { search: { nodes: [] } } })
    },
  )
  assert.equal(sent.method, 'POST')
  assert.equal(JSON.parse(sent.body).variables.q, term)
  assert.equal(result.listed.zero, true)
})
test('同じ在庫を価格と確認状況でまとめ、古い代表の URL を消す', async () => {
  const events = []
  const urls = [
    'https://www.2ndstreet.jp/goods/detail/goodsId/1234567890123',
    'https://item.rakuten.co.jp/jumblestore/1234567890123/',
  ]
  await search(
    plan,
    selected('2ndstreet', '2ndstreet-rakuten'),
    async (job) => {
      if (job.role === 'item') return { status: 'Failed', why: '取得不可' }
      const i = Number(job.site.endsWith('rakuten'))
      return {
        listed: {
          zero: false,
          follow: [],
          offers: [{ url: urls[i], name: 'XM5', priceIncl: 200 - i }],
        },
      }
    },
    (e) => events.push(e),
    new AbortController().signal,
  )
  const byUrl = new Map()
  for (const { EvChanged: e } of events)
    if (e) {
      for (const u of e.remove) byUrl.delete(u)
      for (const f of e.upsert) byUrl.set(f.url, f)
    }
  assert.deepEqual([...byUrl.keys()], [urls[1]])
  assert.deepEqual(byUrl.get(urls[1]).duplicates, [urls[0]])
})

test('検索語を広げた追加分は題に元の型番が含まれるものだけ', async () => {
  const events = []
  const roles = []
  await search(
    { ...plan, terms: ['NA-LX127C'] },
    selected('yahuoku'),
    async (job) => {
      roles.push([job.role, job.term])
      const offers =
        job.role === 'list'
          ? []
          : ['NA-LX127CL', 'NA-LX127A'].map((name) => ({
              name,
              url: 'https://shop.example/' + name,
            }))
      return { listed: { offers, zero: offers.length === 0, follow: [] } }
    },
    (e) => events.push(e),
    new AbortController().signal,
  )
  assert.deepEqual(roles, [
    ['list', 'NA-LX127C'],
    ['wider', 'NA-LX127'],
  ])
  assert.deepEqual(
    events[1].EvChanged.upsert.map((f) => f.name),
    ['NA-LX127CL'],
  )
})
test('本文の読み取りに上限があり、失敗を該当なしと表示しない', async () => {
  const events = await collect(['hardoff'], () => reply(new Uint8Array(4 * 1024 * 1024 + 1)))
  assert.equal(events[1].EvChanged.coverage[0].status, 'Failed')
})
test('購入ページと一覧で値が違えば注記を付ける', async () => {
  const events = await collect(['hardoff'], (u) =>
    reply(fixture(u.includes('search') ? 'hardoff/search' : 'hardoff/item')),
  )
  const checked = events
    .flatMap((e) => e.EvChanged?.upsert ?? [])
    .filter((f) => f.checking === 'Confirmed')
  assert.ok(checked.some((f) => f.notes.some((n) => n.includes('一覧の税込価格'))))
})

test('全カタログの新品・中古・両方で、全検索が完了または対象外になる', async () => {
  for (const market of ['AnyMarket', 'UsedOnly', 'NewOnly']) {
    const p = { ...plan, market, terms: ['椅子', 'ソファ'] }
    const changes = [],
      calls = []
    await search(
      p,
      channels,
      (job) =>
        attempt(job, async (url, init) => {
          calls.push({ url, init })
          return reply('<title>テスト用の空のページ</title>')
        }),
      (e) => changes.push(e),
      new AbortController().signal,
    )
    const initial = changes[0].EvStarted.coverage
    assert.equal(new Set(initial.map((c) => c.site)).size, channels.length)
    const key = (c) => [c.site, c.term, c.market].join('/')
    const done = changes.flatMap((e) => e.EvChanged?.coverage ?? [])
    assert.deepEqual(
      done.map(key).sort(),
      initial
        .filter((c) => c.status === 'Pending')
        .map(key)
        .sort(),
    )
    assert.ok(
      !done.some(
        (c) =>
          c.status === 'Pending' ||
          c.statusText.includes('対象外のURL') ||
          c.statusText.includes('一致しない'),
      ),
    )
    assert.ok(calls.length >= done.length)
    assert.ok(changes.at(-1).EvFinished)
  }
})
