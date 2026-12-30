import {
  channels,
  classify,
  clean,
  contains,
  decodeBody,
  imageUrl,
  int,
  jst,
  lower,
  matches,
  matchesItem,
  publicUrl,
  searchUrl,
  total,
  widen,
  type Channel,
  type Market,
  type Offer,
  type Plan,
  type Reading,
} from './core.ts'
import { list, type Listed } from './list.ts'
import { item, missing } from './item.ts'

export type Job = {
  site: string
  url: string
  term: string
  role: 'list' | 'follow' | 'wider' | 'item'
  deadline: number
}
type Trouble = { status: 'Blocked' | 'Stopped' | 'Failed' | 'TimedOut'; why: string }
export type Result = Trouble | { listed: Listed } | { reading: Reading }
const failed = (why: string): Trouble => ({ status: 'Failed', why })
export const timeout: Trouble = { status: 'TimedOut', why: '時間切れ' }
export async function boundedBody(body: ReadableStream<Uint8Array> | null, limit: number) {
  if (!body) return new Uint8Array()
  const reader = body.getReader()
  const chunks: Uint8Array[] = []
  let n = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    n += value.length
    if (n > limit) {
      await reader.cancel()
      throw new RangeError('本文が大きすぎます')
    }
    chunks.push(value)
  }
  const bytes = new Uint8Array(n)
  let offset = 0
  for (const chunk of chunks) {
    bytes.set(chunk, offset)
    offset += chunk.length
  }
  return bytes
}

// 外部への取得はここだけ。利用者の URL や Cookie、認証ヘッダーは受け取らない。
export async function attempt(job: Job, send = fetch): Promise<Result> {
  const c = channels.find((c) => c.id === job.site)
  const { url, role, term } = job
  if (!c || !publicUrl(url)?.startsWith('https://')) return failed('対象外のURL')
  const allowed =
    role === 'item'
      ? matchesItem(c, url)
      : role === 'follow'
        ? (c.id === 'sofmap' &&
            url.startsWith('https://www.sofmap.com/product_list_parts.aspx?')) ||
          (c.id === 'kakaku' && /^https:\/\/kakaku\.com\/item\/[KJ]\d+\/(shop\/)?$/.test(url))
        : [c.new, c.used].some((t) => t && searchUrl(c, t, term) === url)
  if (!allowed) return failed('販路のURLと一致しない')
  const post = role === 'list' ? c.post : null
  const headers = new Headers({
    'accept-language': 'ja,en;q=0.5',
    accept: 'text/html,application/json',
  })
  if (c.referer) headers.set('Referer', c.referer)
  if (post) {
    headers.set('Content-Type', 'application/json')
    for (const [k, v] of post.headers) headers.set(k, v)
  }
  const ms = Math.min(job.deadline - Date.now(), 12000)
  if (ms <= 0) return timeout
  const signal = AbortSignal.timeout(ms)
  try {
    const response = await send(url, {
      redirect: 'manual',
      method: post ? 'POST' : 'GET',
      headers,
      body: post?.body.replace('"{q}"', () => JSON.stringify(term)),
      signal,
    })
    const code = response.status
    if (!response.ok && !(code === 404 && role === 'list')) {
      await response.body?.cancel()
      return {
        status: [403, 429].includes(code) ? 'Blocked' : code === 503 ? 'Stopped' : 'Failed',
        why: 'HTTP ' + code,
      }
    }
    const html = decodeBody(
      await boundedBody(response.body, 4 * 1024 * 1024),
      response.headers.get('content-type') ?? '',
    )
    if (
      /<title[^>]*>\s*(Access Denied|Just a moment|Attention Required|Robot Check|ロボットではない)/i.test(
        html,
      ) ||
      html.includes('cf-chl-widget')
    )
      return { status: 'Blocked', why: 'アクセス制限' }
    if (html.includes('bm-verify')) return { status: 'Stopped', why: 'ブラウザで確認が必要' }
    if (role === 'item') return { reading: item(c, url, html) }
    const parsed = list(c, url, html, code, term)
    if (code === 404 && !parsed.zero) return failed('HTTP 404')
    return { listed: parsed }
  } catch (e) {
    return signal.aborted
      ? timeout
      : failed(e instanceof RangeError ? 'ページが大きすぎます' : '取得または読み取りに失敗')
  }
}

type Row = {
  site: string
  siteName: string
  category: string
  icon: string | null
  term: string
  market: Market
  status: string
  statusText: string
  found: number
  links: string[]
}
function lookups(plan: Plan, sites: Channel[]) {
  const rows: Row[] = []
  for (const c of sites)
    for (const term of plan.terms) {
      const add = (market: Market, template: string | null, skip?: string) => {
        const url = template ? searchUrl(c, template, term) : null
        const link = (c.post ? null : url) || c.home
        const status = skip
          ? 'OutOfScope'
          : url
            ? 'Pending'
            : c.tier === '不可'
              ? 'BlockedBefore'
              : c.tier === '停止中'
                ? 'StoppedBefore'
                : 'NeedsBrowser'
        rows.push({
          site: c.id,
          siteName: c.name,
          category: c.category,
          term,
          market,
          status,
          statusText: skip || (!url ? c.note || c.tier : ''),
          found: 0,
          icon: link ? imageUrl('/favicon.ico', link) : null,
          links: link ? [link] : [],
        })
      }
      if (c.kinds.includes('KInfo')) add('New', null, '価格以外の情報源')
      else if (!c.new && !c.used) add(c.kinds.includes('KNew') ? 'New' : 'Used', null)
      else if (plan.market === 'NewOnly') add('New', c.new, c.new ? undefined : '中古だけ')
      else if (plan.market === 'UsedOnly') {
        const t =
          c.used ?? (c.kinds.some((k) => ['KUsed', 'KAuction', 'KP2P'].includes(k)) ? c.new : null)
        add('Used', t, t ? undefined : '新品だけ')
      } else {
        if (c.new) add('New', c.new)
        if (c.used) add('Used', c.used)
      }
    }
  return rows
}

// 個別ページで確認した値を優先し、一覧からの変化を残す。
function withChanges(listed: Offer, reading: Reading) {
  const notes = [...(reading.notes ?? [])]
  if (
    listed.priceIncl != null &&
    reading.priceIncl != null &&
    listed.priceIncl !== reading.priceIncl
  ) {
    notes.push('一覧の税込価格は¥' + listed.priceIncl + '。購入ページでは¥' + reading.priceIncl)
  }
  if (listed.stock && reading.stock && listed.stock !== reading.stock)
    notes.push('一覧の在庫表示は「' + stocks[listed.stock] + '」')
  if (
    listed.shipping &&
    reading.shipping &&
    (listed.shipping !== reading.shipping || listed.fee !== reading.fee)
  )
    notes.push('送料の表示が一覧と異なります')
  return { ...reading, notes }
}
const shipping = {
  Free: '送料無料',
  ByDestination: '送料は配送先しだい',
  BuyerPays: '送料は購入者負担',
  ShipUnknown: '送料?',
  Fixed: '送料',
  FreeOver: '送料',
}
const stocks = {
  Selling: '販売中',
  InStock: '在庫あり',
  OutOfStock: '在庫なし',
  Backorder: '取り寄せ',
  Sold: '売却済み',
  Auction: 'オークション',
}
function finding(row: Row, o: Offer, checking: string, checkingNote: string | null = null) {
  const { site, siteName, category, icon, market } = row
  const dutyUnknown = site === 'buyma' && !('adapter' in o)
  const fee = o.threshold?.[1] ?? o.fee
  const ship =
    fee != null
      ? '送料¥' + fee + (o.threshold ? '（¥' + o.threshold[0] + '以上無料）' : '')
      : o.shipping
        ? shipping[o.shipping]
        : '送料?'
  return {
    site,
    siteName,
    category,
    icon,
    url: o.url,
    name: clean(o.name) || null,
    image: imageUrl(o.image, o.url),
    seller: clean(o.seller, 100) || null,
    priceIncl: int(o.priceIncl),
    priceExcl: int(o.priceExcl),
    atLeast: lower(o),
    payable: dutyUnknown ? null : total(o),
    points: int(o.points),
    pointsSignedIn: false,
    condition: clean(o.condition, 100) || null,
    stock: o.stock ? stocks[o.stock] : '在庫?',
    shipping: ship,
    frame: classify(o, market),
    checking,
    checkingNote,
    bids: int(o.bids),
    endsAt: clean(o.endsAt, 60) || null,
    duplicates: [] as string[],
    notes: dutyUnknown ? ['関税・輸入消費税は購入ページで要確認'] : (o.notes ?? []),
    at: jst(),
  }
}
type Finding = ReturnType<typeof finding>
const stockId = (url: string) =>
  url.match(
    /^https:\/\/(?:store\.shopping\.yahoo\.co\.jp\/ssol-shopping|item\.rakuten\.co\.jp\/jumblestore|www\.2ndstreet\.jp\/goods\/detail\/goodsId)\/(\d{13})(?:\.html|\/|$)/,
  )?.[1] ?? url
const cheapest = (a: Offer, b: Offer) => (lower(a) ?? Infinity) - (lower(b) ?? Infinity)
function selected(plan: Plan, o: Offer) {
  if (!matches(plan, o)) return false
  if (!plan.smart) return true
  const accessory =
    /(?:空箱|箱のみ|本体なし|イヤーパッド|イヤーピース|保護フィルム|交換用|ケースのみ|カバーのみ|ケーブルのみ)/g
  return !clean(o.name)
    .match(accessory)
    ?.some((word) => !contains(plan.smart, word))
}

export async function search(
  plan: Plan,
  sites: Channel[],
  get: (job: Job) => Promise<Result>,
  emit: (event: object) => void,
  signal: AbortSignal,
) {
  const deadline = Date.now() + 60000
  const coverage = lookups(plan, sites)
  emit({ EvStarted: { coverage: structuredClone(coverage), catalog: sites.length } })
  let sighted = 0,
    accepted = 0,
    readDone = 0,
    rejected = 0,
    calls = 0
  const picked = new Set<string>(),
    blocked = new Set<string>()
  const removed = new Set<string>()
  const hosts = new Map<string, Promise<Result>>()
  const excluded = (n: number) => (n ? [{ by: '検索条件', count: n }] : [])
  const tally = () => ({
    sighted,
    accepted,
    readDone,
    toRead: picked.size,
    excluded: excluded(sighted - accepted),
    excludedAfterRead: excluded(rejected),
  })
  const seen = new Map<string, Finding>()
  const byStock = new Map<string, Map<string, Finding>>()
  function change(rows: Row[], next: Finding[], deleted: string[] = []) {
    const keys = new Set<string>()
    for (const url of deleted) {
      removed.add(url)
      keys.add(stockId(url))
      byStock.get(stockId(url))?.delete(url)
    }
    for (const f of next) {
      if (removed.has(f.url)) continue
      const key = stockId(f.url)
      const group = byStock.get(key) ?? new Map<string, Finding>()
      if (group.has(f.url) && f.checking === 'NotRead') continue
      group.set(f.url, f)
      byStock.set(key, group)
      keys.add(key)
    }
    const upsert: Finding[] = [],
      remove: string[] = []
    for (const key of keys) {
      const rank = (f: Finding) =>
        ['Confirmed', 'Partial'].includes(f.checking) ? (f.checking === 'Confirmed' ? 0 : 1) : 2
      const group = [...byStock.get(key)!.values()].sort(
        (a, b) => rank(a) - rank(b) || (a.atLeast ?? Infinity) - (b.atLeast ?? Infinity),
      )
      const old = seen.get(key)
      if (old && old.url !== group[0]?.url) remove.push(old.url)
      if (!group.length) seen.delete(key)
      else {
        const winner = { ...group[0], duplicates: group.slice(1).map((f) => f.url) }
        upsert.push(winner)
        seen.set(key, winner)
      }
    }
    emit({ EvChanged: { coverage: rows, upsert, remove, tally: tally() } })
  }
  async function request(
    c: Channel,
    url: string,
    term: string,
    role: Job['role'],
  ): Promise<Result> {
    if (signal.aborted || Date.now() >= deadline) return timeout
    const host = new URL(url).hostname
    // 複数の店が同じモールを使う場合も、先の応答を見てから次を送る。
    const previous = hosts.get(host)
    const run = async (): Promise<Result> => {
      if (previous) await previous
      if (signal.aborted || Date.now() >= deadline) return timeout
      if (blocked.has(host)) return { status: 'Blocked', why: 'この検索でブロック済み' }
      if (++calls > 960) return failed('1回の検索の上限')
      try {
        const result = await get({ site: c.id, url, term, role, deadline })
        if ('status' in result && result.status === 'Blocked') blocked.add(host)
        return result
      } catch {
        return failed('取得に失敗')
      }
    }
    const pending = run()
    hosts.set(host, pending)
    try {
      return await pending
    } finally {
      if (hosts.get(host) === pending) hosts.delete(host)
    }
  }
  async function one(row: Row) {
    const c = sites.find((s) => s.id === row.site)!
    const template = (row.market === 'New' ? c.new : (c.used ?? c.new))!
    const term = row.term
    const offers = new Map<string, Offer>()
    const todo = [searchUrl(c, template, term)]
    const wider = c.widen ? widen(term) : null
    let trouble: Trouble | undefined,
      zero = false
    async function read(url: string, role: 'list' | 'follow' | 'wider') {
      const r = await request(c, url, role === 'wider' ? wider!.term : term, role)
      if ('status' in r) {
        trouble = r
        return
      }
      if (!('listed' in r)) return
      const found = r.listed
      zero ||= found.zero
      if (role !== 'wider')
        for (const u of found.follow)
          if (publicUrl(u) && !todo.includes(u) && todo.length < 5) todo.push(u)
      for (const o of found.offers) {
        if (
          !publicUrl(o.url) ||
          (role === 'wider' && !wider!.has.every((w) => contains(o.name, w)))
        )
          continue
        if (!offers.has(o.url)) offers.set(o.url, o)
      }
    }
    for (const [i, url] of todo.entries()) await read(url, i ? 'follow' : 'list')
    if (wider && !signal.aborted) {
      const url = searchUrl(c, template, wider.term)
      row.links.push(url)
      await read(url, 'wider')
    }
    if (signal.aborted) return []
    const found = offers.size
    const known = ['HTTP可', '一覧だけHTTP可'].includes(c.tier)
    const status = found
      ? 'Found'
      : (trouble?.status ?? (zero ? 'Zero' : known ? 'Failed' : 'Unreadable'))
    const statusText = [
      found
        ? '取得' + found + '件'
        : zero && !trouble
          ? '0件'
          : trouble
            ? ''
            : '売り物を読めなかった',
      trouble?.why,
      wider ? '「' + wider.term + '」でも検索' : '',
    ]
      .filter(Boolean)
      .join('・')
    const candidates = [...offers.values()].filter((o) => selected(plan, o)).sort(cheapest)
    sighted += found
    accepted += candidates.length
    change(
      [{ ...row, status, statusText, found }],
      candidates.map((o) => finding(row, o, 'NotRead')),
    )
    return candidates.map((offer) => ({ offer, row, c }))
  }

  // すべての語を合わせて、同じ販路・新品中古の組ごとに安い順で3件。
  async function verify(rows: Row[]) {
    const candidates = []
    for (const row of rows) {
      if (signal.aborted) return
      candidates.push(...(await one(row)))
    }
    const pages = []
    for (const { offer, row, c } of candidates.sort((a, b) => cheapest(a.offer, b.offer))) {
      if (pages.length === 3) break
      const { url } = offer
      if (picked.has(url) || removed.has(url) || c.id === 'kakaku' || c.tier === '一覧だけHTTP可')
        continue
      const adapter = matchesItem(c, url)
        ? c
        : c.id === 'yahuoku'
          ? sites.find((s) => s.id === 'paypayfleamarket' && matchesItem(s, url))
          : null
      if (adapter) {
        picked.add(url)
        pages.push({ offer, row, adapter })
      }
    }
    if (!pages.length || signal.aborted) return
    change(
      [],
      pages.map(({ row, offer }) => finding(row, offer, 'Waiting')),
    )
    for (const { offer, row, adapter } of pages) {
      if (signal.aborted) return
      const { url } = offer
      const r = await request(adapter, url, row.term, 'item')
      if (signal.aborted) return
      readDone++
      if (!('reading' in r))
        change([], [finding(row, offer, 'Unread', 'status' in r ? r.why : '読めず')])
      else if (!matches(plan, r.reading)) {
        rejected++
        change([], [], [url])
      } else {
        const absent = missing(r.reading)
        if (absent.length - (r.reading.adapter ? 0 : 1) === 7)
          change([], [finding(row, offer, 'Unread', '商品情報を読めなかった')])
        else
          change(
            [],
            [
              finding(
                row,
                withChanges(offer, r.reading),
                absent.length ? 'Partial' : 'Confirmed',
                absent.length ? absent.join('・') + 'を読めなかった' : null,
              ),
            ],
          )
      }
    }
  }
  // 同じ販路の検索は順に処理。異なるホストの取得は並行してよい。
  const groups = new Map<string, Row[]>()
  for (const r of coverage)
    if (r.status === 'Pending') {
      const key = r.site + '/' + r.market
      const group = groups.get(key) ?? []
      group.push(r)
      groups.set(key, group)
    }
  const queue = [...groups.values()]
  await Promise.all(
    Array.from({ length: Math.min(32, queue.length) }, async () => {
      while (queue.length && !signal.aborted) await verify(queue.shift()!)
    }),
  )
  if (!signal.aborted) emit({ EvFinished: tally() })
}
