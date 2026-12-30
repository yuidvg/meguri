import * as v from 'valibot'
import { checked, clean, imageUrl, int, Invalid, jst, publicUrl } from './core.ts'

// 検索結果はブラウザから返ってくる。再表示時に Elm が読める列だけを保存する。
const str = v.string()
const optionalText = v.nullable(str)
const n = v.pipe(
  v.number(),
  v.check((x) => int(x) !== null),
)
const amount = v.nullable(n)
const image = v.pipe(
  optionalText,
  v.transform((s) => imageUrl(s)),
)
const links = v.pipe(
  v.array(str),
  v.transform((xs) => xs.filter((u) => publicUrl(u))),
)
const site = { site: str, siteName: str, category: str, icon: image }
const metaFields = { by: optionalText, note: optionalText }
const excluded = v.array(v.object({ by: str, count: n }))
const snapshot = v.object({
  asked: v.pipe(str, v.maxLength(300)),
  interpretation: v.object({ ...metaFields, plan: v.unknown() }),
  findings: v.pipe(
    v.array(
      v.object({
        ...site,
        url: str,
        name: optionalText,
        image,
        payable: amount,
        priceIncl: amount,
        priceExcl: amount,
        atLeast: amount,
        points: amount,
        pointsSignedIn: v.boolean(),
        shipping: str,
        stock: str,
        condition: optionalText,
        seller: optionalText,
        frame: v.picklist(['BuyNow', 'Bidding', 'Flawed', 'Secondhand', 'Gone']),
        checking: v.picklist(['NotRead', 'Waiting', 'Confirmed', 'Partial', 'Unread']),
        checkingNote: optionalText,
        bids: amount,
        endsAt: optionalText,
        duplicates: links,
        notes: v.array(str),
        at: str,
      }),
    ),
    v.maxLength(3000),
  ),
  coverage: v.array(
    v.object({
      ...site,
      term: str,
      market: v.picklist(['New', 'Used']),
      links,
      found: n,
      statusText: str,
      status: v.picklist([
        'Pending',
        'Found',
        'Zero',
        'Blocked',
        'Stopped',
        'Unreadable',
        'TimedOut',
        'Failed',
        'OutOfScope',
        'NeedsBrowser',
        'BlockedBefore',
        'StoppedBefore',
      ]),
    }),
  ),
  tally: v.nullable(
    v.object({
      sighted: n,
      accepted: n,
      excluded,
      excludedAfterRead: excluded,
      toRead: n,
      readDone: n,
    }),
  ),
  conclusion: v.nullable(
    v.object({
      ...metaFields,
      paragraphs: v.array(v.array(v.union([v.object({ Say: str }), v.object({ Mention: str })]))),
    }),
  ),
})

// SQLite の行サイズ制限より小さく分けて、見出しと本文を一度に書く。
const encoder = new TextEncoder()
const chunk = 1024 * 1024
export function saved(
  storage: DurableObjectStorage,
  method: string,
  id: string | undefined,
  input: unknown,
) {
  const sql = storage.sql
  sql.exec(
    'CREATE TABLE IF NOT EXISTS saved (id TEXT PRIMARY KEY, meta TEXT NOT NULL, size INTEGER NOT NULL)',
  )
  sql.exec(
    'CREATE TABLE IF NOT EXISTS contents (id TEXT, seq INTEGER, data BLOB, PRIMARY KEY(id,seq))',
  )
  const missing = () => new Response('保存した検索が見つかりません', { status: 404 })
  if (method === 'POST' && !id) {
    const parsed = v.safeParse(snapshot, input, { abortEarly: true })
    if (!parsed.success || !clean(parsed.output.asked))
      throw new Invalid('保存する検索の形式が正しくありません')
    const req = parsed.output
    const plan = checked(req.interpretation.plan)
    const findings = req.findings.filter((f) => publicUrl(f.url))
    const { coverage } = req
    if (!findings.length && !coverage.length) throw new Invalid('保存できる検索結果がありません')
    const allowed = new Set(findings.map((f) => f.url))
    const conclusion = req.conclusion
      ? {
          ...req.conclusion,
          paragraphs: req.conclusion.paragraphs.map((p) =>
            p.filter((part) => 'Say' in part || allowed.has(part.Mention)),
          ),
        }
      : null
    const data = encoder.encode(
      JSON.stringify({
        asked: req.asked,
        findings,
        coverage,
        interpretation: { ...req.interpretation, plan },
        tally: req.tally ?? null,
        conclusion,
      }),
    )
    if (data.length > 4194304) return new Response('保存は4MBまで', { status: 413 })
    const prices = findings.map((f) => f.atLeast).filter((n) => n !== null)
    const savedAt = jst()
    const base = savedAt.slice(0, 19).replaceAll(/[-:]/g, '').replace('T', '-')
    return storage.transactionSync(() => {
      const used = sql.exec('SELECT count(*) AS n, coalesce(sum(size),0) AS bytes FROM saved').one()
      if (Number(used.bytes) + data.length > 900 * 1024 * 1024)
        throw new Invalid('保存容量がいっぱいです。以前の検索を削除してください')
      if (Number(used.n) >= 500) throw new Invalid('保存は500件までです')
      let key = base
      for (let i = 2; sql.exec('SELECT 1 FROM saved WHERE id=?', key).toArray().length; i++)
        key = base + '-' + i
      const meta = {
        id: key,
        asked: req.asked,
        savedAt,
        count: findings.length,
        cheapest: prices.length ? Math.min(...prices) : null,
      }
      sql.exec('INSERT INTO saved VALUES (?,?,?)', key, JSON.stringify(meta), data.length)
      for (let i = 0; i < data.length; i += chunk)
        sql.exec('INSERT INTO contents VALUES (?,?,?)', key, i, data.slice(i, i + chunk).buffer)
      return Response.json(meta)
    })
  }
  if (id && method === 'GET') {
    const row = sql.exec('SELECT meta FROM saved WHERE id=?', id).toArray()[0]
    if (!row) return missing()
    const decoder = new TextDecoder()
    let text = ''
    for (const r of sql.exec('SELECT data FROM contents WHERE id=? ORDER BY seq', id))
      text += decoder.decode(r.data as ArrayBuffer, { stream: true })
    return Response.json({
      meta: JSON.parse(String(row.meta)),
      search: JSON.parse(text + decoder.decode()),
    })
  }
  if (id && method === 'DELETE')
    storage.transactionSync(() => {
      sql.exec('DELETE FROM contents WHERE id=?', id)
      sql.exec('DELETE FROM saved WHERE id=?', id)
    })
  else if (method !== 'GET') return missing()
  return Response.json(
    sql
      .exec('SELECT meta FROM saved ORDER BY id DESC')
      .toArray()
      .map((r) => JSON.parse(String(r.meta))),
  )
}
