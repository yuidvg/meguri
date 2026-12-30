import { load, type Dom } from './dom.ts'
import { matchesItem, publicUrl, yen, type Offer, type Channel } from './core.ts'
import { squish, strip } from './html.ts'
import type { Listed } from './list.ts'

// 直販では商品リンクから次の商品の手前までを1枚のカードとする。
export function stores(c: Channel, page: string, $: Dom, html: string): Listed {
  const id = c.adapter
  const region = id === 'dinos' ? '#listPreview' : id === 'hands' ? '#search-result-list' : null
  const root = region ? $(region).first() : $.root()
  const links = new Map<string, number>()
  $('[href]', root).each((_, e) => {
    const href = $(e).attr('href')
    const url = publicUrl(
      ['kohnan', 'dinos', 'cado', 'okoku'].includes(id) ? strip(href) : href,
      page,
    )
    if (url && matchesItem(c, url) && !links.has(url) && e.startIndex != null)
      links.set(url, e.startIndex)
  })
  const offers: Offer[] = []
  const cards = [...links]
  for (const [i, [url, index]] of cards.entries()) {
    const card = load(html.slice(index, Math.min(cards[i + 1]?.[1] ?? html.length, index + 40000)))
    card('script,style').remove()
    const text = squish(card.root().text())
    const imgs = card('img').toArray()
    const alt = imgs.map((img) => card(img).attr('alt')).find((t) => t && t.length > 3)
    const name =
      (['iosys', 'dinos'].includes(id) && squish(card('.name').first().text())) ||
      alt ||
      card('a')
        .toArray()
        .map((a) => squish(card(a).contents().first().text()))
        .find((t) => t.length > 3)
    const image = imgs
      .sort(
        (a, b) =>
          Number(
            !!card(b)
              .attr('alt')
              ?.includes(name?.slice(0, 6) ?? ''),
          ) -
          Number(
            !!card(a)
              .attr('alt')
              ?.includes(name?.slice(0, 6) ?? ''),
          ),
      )
      .flatMap((e) =>
        ['data-src', 'data-original', 'src'].map((k) => publicUrl(card(e).attr(k), page)),
      )
      .find(Boolean)
    const cls = (
      {
        hands: 'price',
        japanet: 'product-price-cell',
        ishibashi: 'im-product-price',
        buyma: 'Price_Txt',
      } as Record<string, string>
    )[id]
    const priceIncl = yen(
      (cls &&
        card('[class*="' + cls + '"]')
          .first()
          .text()) ||
        text.normalize('NFKC').match(/¥\s*[\d,]+|[\d,]+\s*円/)?.[0],
    )
    if (!name && priceIncl == null) continue
    offers.push({
      url,
      name,
      image,
      priceIncl,
      seller:
        id === 'buyma'
          ? squish(card('.product_Buyer').first().text())
          : id === 'cado'
            ? 'cado'
            : c.name,
      shipping:
        id === 'buyma' && /送料込|送料無料/.test(card('.fab-typo-price').text()) ? 'Free' : null,
      stock:
        id !== 'cado' && /売り切れ|在庫なし|SOLD OUT|品切れ|販売終了/.test(text)
          ? 'OutOfStock'
          : null,
    })
  }
  return {
    offers,
    follow: [],
    zero:
      !offers.length &&
      ((!!region && !!root.length) ||
        /見つかりませんでした|該当する商品がありません|一致する商品はありません/.test(html)),
  }
}
