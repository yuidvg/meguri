import type { Dom } from './dom.ts'
import { clean, int, publicUrl, type Offer } from './core.ts'
export const squish = (s: string) => s.replace(/\s+/g, ' ').trim()
export const strip = (s: string | undefined) => s?.split(/[?#]/)[0]
export function parse(s: string) {
  try {
    return JSON.parse(s)
  } catch {
    return null
  }
}
export function products($: Dom) {
  const found: Record<string, any>[] = []
  function walk(v: any, depth = 0) {
    if (!v || depth > 8) return
    if (Array.isArray(v)) return v.forEach((x) => walk(x, depth + 1))
    if (typeof v !== 'object') return
    if ([v['@type']].flat().some((x) => /^(Product|ProductGroup|IndividualProduct)$/i.test(x)))
      found.push(v)
    for (const key of ['@graph', 'itemListElement', 'item', 'mainEntity'])
      if (v[key]) walk(v[key], depth + 1)
  }
  $('script[type="application/ld+json"]').each((_, e) => {
    walk(parse($(e).text()))
  })
  return found
}
export function stock(s: string): Offer['stock'] {
  if (/在庫なし|売り切れ|品切れ|ご注文できない|販売を終了|OutOfStock|SoldOut|Discontinued/.test(s))
    return 'OutOfStock'
  if (/取[り]?寄|BackOrder|PreOrder|入荷待/.test(s)) return 'Backorder'
  if (
    /在庫あ|在庫有|在庫残|在庫わずか|在庫僅少|在庫限|残り|数量限定|店舗併売|InStock|LimitedAvailability|即納/.test(
      s,
    )
  )
    return 'InStock'
  return null
}
export function fromProduct(p: Record<string, any>, base: string): Offer {
  const variants = Array.isArray(p.hasVariant) ? p.hasVariant : []
  const candidates = [p, ...variants]
    .flatMap((v) => [v?.offers].flat().filter(Boolean))
    .flatMap((o) => [o, ...[o.offers].flat().filter(Boolean)])
  const amount = (o: any) => {
    const spec = [o.priceSpecification].flat()[0]
    const value = o.price ?? o.Price ?? spec?.price
    const curr = o.priceCurrency ?? spec?.priceCurrency
    if (curr && curr !== 'JPY') return null
    if (typeof value === 'string' && /^[0-9]+(?:\.0+)?$/.test(value)) return int(Number(value))
    return int(value)
  }
  const offer =
    candidates.sort((a, b) => (amount(a) ?? Infinity) - (amount(b) ?? Infinity))[0] ?? {}
  const img = [p.image, ...variants.map((v: any) => v.image)].flat().find(Boolean)
  const delivery = [offer.shippingDetails].flat()[0]?.shippingRate
  const condition = String(offer.itemCondition ?? p.itemCondition ?? '')
  return {
    url: publicUrl(p.url ?? offer.url, base) ?? '',
    name: clean(p.name) || null,
    image: img?.url ?? img?.contentUrl ?? img ?? null,
    seller: clean(offer.seller?.name ?? offer.seller) || null,
    condition: condition.includes('NewCondition')
      ? '新品'
      : condition.includes('UsedCondition')
        ? '中古'
        : null,
    priceIncl: amount(offer),
    shipping:
      delivery?.currency === 'JPY' &&
      delivery.value != null &&
      String(delivery.value).match(/^0(?:\.0+)?$/)
        ? 'Free'
        : null,
    stock: stock(offer.availability ?? offer.priceSpecification?.availability ?? ''),
  }
}
