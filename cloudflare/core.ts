import catalog from '../web/frontend/src/Api/channels.json' with { type: 'json' }
import Encoding from 'encoding-japanese'

export const channels = catalog
export type Channel = (typeof catalog)[number]
export type Market = 'Used' | 'New'
export type Plan = {
  terms: string[]
  market: 'AnyMarket' | 'NewOnly' | 'UsedOnly'
  has: string[]
  lacks: string[]
  minPrice: number | null
  maxPrice: number | null
  smart: string | null
}
export type Offer = {
  url: string
  name?: string | null
  priceIncl?: number | null
  priceExcl?: number | null
  points?: number | null
  condition?: string | null
  image?: string | null
  seller?: string | null
  shipping?: 'Free' | 'Fixed' | 'FreeOver' | 'BuyerPays' | 'ByDestination' | 'ShipUnknown' | null
  fee?: number | null
  threshold?: number[]
  stock?: 'InStock' | 'OutOfStock' | 'Selling' | 'Sold' | 'Backorder' | 'Auction' | null
  bids?: number | null
  endsAt?: string | null
  buy?: 'BuyActive' | 'BuyDisabled' | null
  notes?: string[]
}
export type Reading = Offer & { adapter: boolean }
export function clean(s: unknown, n = 300) {
  return typeof s === 'string'
    ? s
        .replace(/[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/g, ' ')
        .trim()
        .slice(0, n)
        .replace(/[\ud800-\udfff]/gu, '�')
    : ''
}
export const int = (s: unknown) =>
  typeof s === 'number' && Number.isSafeInteger(s) && s >= 0 && s <= 2147483647 ? s : null
export const yen = (s?: string | null) => {
  const match = s?.normalize('NFKC').match(/[0-9][0-9,]*/)
  return match ? int(Number(match[0].replaceAll(',', ''))) : null
}
export function publicUrl(value: unknown, base?: string) {
  if (
    typeof value !== 'string' ||
    !value.trim() ||
    value.length > 4096 ||
    /[\\\x00-\x1f]/.test(value)
  )
    return null
  try {
    const u = new URL(value, base)
    if (
      !['http:', 'https:'].includes(u.protocol) ||
      u.username ||
      u.password ||
      u.port ||
      !/\.[a-z][a-z0-9-]*$/i.test(u.hostname) ||
      /\.(local|internal|localhost|lan|home|arpa)$/.test(u.hostname)
    )
      return null
    return u.href
  } catch {
    return null
  }
}
export function imageUrl(v: unknown, base?: string) {
  const url = publicUrl(v, base)
  return url?.startsWith('https://') ? url : null
}
export function matchesItem(c: Channel, url: string) {
  return !!publicUrl(url) && c.patterns.some((p) => new RegExp(p).test(url))
}
export function decodeBody(bytes: Uint8Array, type = '') {
  const charset = (s: string) =>
    s
      .match(/charset\s*=\s*["']?([\w-]+)/i)?.[1]
      .toLowerCase()
      .replace(/[-_]/g, '')
  const enc = charset(type) || charset(new TextDecoder().decode(bytes.subarray(0, 4096)))
  if (enc === 'utf8') return new TextDecoder().decode(bytes)
  if (enc?.includes('euc')) return new TextDecoder('euc-jp').decode(bytes)
  if (!enc || !/jis|932|31j/.test(enc)) {
    try {
      return new TextDecoder('utf-8', { fatal: true }).decode(bytes)
    } catch {
      /* meta の無い CP932 */
    }
  }
  return new TextDecoder('shift_jis').decode(bytes)
}
export function searchUrl(c: Channel, template: string, term: string) {
  const encoded =
    c.enc === 'Utf8'
      ? encodeURIComponent(term)
      : Encoding.convert(
          Encoding.stringToCode(term),
          c.enc === 'EucJp' ? 'EUCJP' : 'SJIS',
          'UNICODE',
        )
          .map((b) =>
            /[\w.~\-]/.test(String.fromCharCode(b))
              ? String.fromCharCode(b)
              : '%' + b.toString(16).padStart(2, '0').toUpperCase(),
          )
          .join('')
  return template.replaceAll('{q}', encoded)
}
export function widen(q: string) {
  const has: string[] = []
  const term = q
    .normalize('NFKC')
    .split(/\s+/)
    .map((w) => {
      const cut = w.replace(/(\d)[a-z]+$/i, '$1')
      if (w !== cut) has.push(w)
      return cut
    })
    .join(' ')
  return has.length ? { term, has } : null
}
export function total(o: Offer) {
  const p = o.priceIncl
  if (p == null) return null
  if (o.shipping === 'Free') return p
  if (o.shipping === 'Fixed' && o.fee != null) return int(p + o.fee)
  if (o.shipping === 'FreeOver' && o.threshold)
    return int(p + (p >= o.threshold[0] ? 0 : o.threshold[1]))
  return null
}
export const lower = (o: Offer) => total(o) ?? o.priceIncl ?? o.priceExcl ?? null
export function classify(o: Offer, market: Market) {
  if (o.stock === 'Sold' || o.stock === 'OutOfStock') return 'Gone'
  if (o.stock === 'Auction') return 'Bidding'
  const text = ((o.name ?? '') + ' ' + (o.condition ?? '')).normalize('NFKC')
  if (
    /ジャンク|訳あり|わけあり|難あり|アウトレット|展示品|動作未確認|部品取り|現状品|B級|damaged/i.test(
      text,
    )
  )
    return 'Flawed'
  if (/新品|未使用|new/i.test(o.condition ?? '') && !text.includes('中古')) return 'BuyNow'
  return market === 'Used' ||
    /中古|used|ランク|rank|傷や汚れ|やや傷|目立った傷|全体的に状態が悪い|good|acceptable|refurbished|整備済/i.test(
      text,
    )
    ? 'Secondhand'
    : 'BuyNow'
}
export class Invalid extends Error {}
export function checked(input: unknown): Plan {
  if (!input || typeof input !== 'object') throw new Invalid('検索条件が不正です')
  const p = input as Plan
  const words = (v: unknown, max: number) => {
    if (!Array.isArray(v) || v.some((x) => typeof x !== 'string'))
      throw new Invalid('検索条件が不正です')
    const ws = [...new Set(v.map((x) => clean(x, 80)).filter(Boolean))]
    if (ws.length > max) throw new Invalid('検索条件が多すぎます')
    return ws
  }
  if (
    !p ||
    !['AnyMarket', 'NewOnly', 'UsedOnly'].includes(p.market) ||
    [p.minPrice, p.maxPrice].some((v) => v !== null && int(v) == null)
  )
    throw new Invalid('検索条件が不正です')
  const terms = words(p.terms, 3)
  if (p.minPrice !== null && p.maxPrice !== null && p.minPrice > p.maxPrice)
    throw new Invalid('価格の下限が上限を超えています')
  if (!terms.length || terms.some((t) => t === '.' || t === '..'))
    throw new Invalid('検索語を入れてください')
  return {
    terms,
    market: p.market,
    minPrice: p.minPrice,
    maxPrice: p.maxPrice,
    has: words(p.has, 5),
    lacks: words(p.lacks, 8),
    smart: clean(p.smart) || null,
  }
}
const fold = (s: string) =>
  s
    .normalize('NFKC')
    .toLowerCase()
    .replace(/[\s‐‑–—−ー-]/g, '')
export function contains(name: string | null | undefined, w: string) {
  return fold(name ?? '').includes(fold(w))
}
export function matches(p: Plan, o: Offer) {
  const price = o.priceIncl ?? o.priceExcl
  return (
    (price == null ||
      ((p.minPrice == null || price >= p.minPrice) &&
        (p.maxPrice == null || price <= p.maxPrice))) &&
    p.has.every((w) => contains(o.name, w)) &&
    p.lacks.every((w) => !contains(o.name, w))
  )
}
export const jst = () => new Date(Date.now() + 9 * 3600000).toISOString().slice(0, 19) + '+09:00'
