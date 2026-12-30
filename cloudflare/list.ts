import { load, type Dom } from './dom.ts'
import { contains, clean, int, publicUrl, yen, type Channel, type Offer } from './core.ts'
import { squish, strip, parse, products, fromProduct, stock } from './html.ts'
import { stores } from './stores.ts'

export type Listed = { offers: Offer[]; zero: boolean; follow: string[] }
const empty = (zero: boolean, follow: string[] = []): Listed => ({ offers: [], zero, follow })
const parts = (url: string) => url.replace('/search_result.aspx', '/product_list_parts.aspx')
const taxed = (s: string) => (s.includes('税込') ? yen(s) : null)
const join = (...words: string[]) => words.filter(Boolean).join(' ')
export const direct = [
  'loft',
  'kohnan',
  'dinos',
  'japanet',
  'iosys',
  'cainz',
  'costco',
  'ikea',
  'hands',
  'ishibashi',
  'cado',
  'okoku',
  'akachan',
  'buyma',
]
const zeros: Record<string, RegExp> = {
  'rakuten-books': /内には商品が見つかりませんでした/,
  yodobashi: /の検索に一致する商品は見つかりませんでした/,
  paypayfleamarket: /一致する商品が見つからなかったため/,
  buyma: /お探しの条件にあてはまる商品は見つかりませんでした/,
  askul: /検索結果は0件でした/,
  ishibashi: /result-info-hitnum">0</,
  tanomail: /に該当する商品はございませんでした/,
  sofmap: /該当商品がありませんでした/,
}
export function list(c: Channel, page: string, html: string, status: number, term: string): Listed {
  const id = c.adapter
  if (zeros[id]?.test(html) || (status === 404 && ['hardoff', 'nojima'].includes(id)))
    return empty(true)
  if (id === 'sofmap' && page.includes('/search_result.aspx')) return empty(false, [parts(page)])
  if (c.post) {
    const nodes = parse(html)?.data?.search?.nodes
    if (!Array.isArray(nodes)) return empty(false)
    const offers: Offer[] = []
    for (const n of nodes) {
      if (typeof n?.title !== 'string' || typeof n.handle !== 'string' || !n.handle) continue
      const v = n.variants?.nodes?.[0]
      offers.push({
        url: new URL('/products/' + encodeURIComponent(n.handle), page).href,
        name: clean(n.title),
        image: n.featuredImage?.url ?? null,
        seller: c.name,
        priceIncl: v?.price?.currencyCode === 'JPY' ? int(Math.round(v.price.amount)) : null,
        stock: v?.availableForSale == null ? null : v.availableForSale ? 'InStock' : 'OutOfStock',
      })
    }
    return { offers, zero: !offers.length, follow: [] }
  }
  if (id === 'jmty') html = html.split('受付終了投稿一覧', 1)[0]
  const $ = load(html)
  if (direct.includes(id)) return stores(c, page, $, html)
  if (id === 'kakaku') return kakaku($, page, html)
  const offers: Offer[] = [],
    follow: string[] = []
  const seen = new Set<string>()
  const add = (href: string | undefined, o: Omit<Offer, 'url'>) => {
    const url = publicUrl(href, page)
    if (!url || seen.has(url)) return
    seen.add(url)
    offers.push({ ...o, url })
  }
  // カードの内側だけで名前・額・画像を対応させる。
  function cards(
    sel: string,
    read: (
      text: (s: string) => string,
      attr: (s: string, k?: string) => string | undefined,
      has: (s: string) => boolean,
      el: ReturnType<typeof $>,
    ) => void,
  ) {
    $(sel).each((_, node) => {
      const el = $(node)
      read(
        (s) => squish((s ? el.find(s).first() : el).text()),
        (s, k = 'href') => (s ? el.find(s) : el).first().attr(k),
        (s) => !!el.find(s).length,
        el,
      )
    })
  }
  switch (id) {
    case 'rakuten':
      cards('.searchresultitem', (t, a) => {
        const price = yen(a('[data-price]', 'data-price')),
          tax = a('[data-price]', 'data-tax-included') !== 'false'
        const ship =
          t('[class*="free-shipping"]') || t('').match(/送料(?:無料|込|[\d,]+円)/)?.[0] || ''
        const fee = yen(ship)
        add(strip(a('[data-link=item]')), {
          name: a('[data-link=item]', 'title') || t('[data-link=item]'),
          priceIncl: tax ? price : null,
          priceExcl: tax ? null : price,
          seller: t('.merchant') || null,
          image: strip(a('img[alt][src]', 'src')),
          shipping: /送料無料|送料込/.test(ship) ? 'Free' : fee != null ? 'Fixed' : null,
          fee,
          points: yen(t('[data-component=bdg-point-display]').match(/^[0-9,]+$/)?.[0]),
        })
      })
      break
    case 'yahoo-shopping': {
      const data = $('[data-beacon],[data-cl-params]')
        .toArray()
        .map((el) =>
          Object.fromEntries(
            ($(el).attr('data-beacon') || $(el).attr('data-cl-params') || '')
              .split(';')
              .map((s) => [s.split(':')[0], s.slice(s.indexOf(':') + 1)]),
          ),
        )
      const used = new Set(data.filter((d) => d._cl_link === 'usedlbl').map((d) => d._cl_position))
      for (const d of data)
        if (d._cl_link === 'title' && d.targurl)
          add('https://' + d.targurl, {
            name: d.tname,
            priceIncl: yen(d.prc),
            points: yen(d.point),
            seller: d.storeid,
            condition: used.has(d._cl_position) ? '中古' : null,
            image:
              d.storeid && d.itemcode
                ? 'https://item-shopping.c.yimg.jp/i/n/' + d.storeid + '_' + d.itemcode
                : null,
          })
      break
    }
    case 'paypayfleamarket':
      cards('a[href^="/item/z"]', (t, a) =>
        add(a(''), {
          name: a('[alt]', 'alt'),
          priceIncl: yen(t('').match(/[\d,]+円/)?.[0]),
          stock: 'Selling',
          shipping: 'Free',
          image: strip(a('[alt]', 'src')),
        }),
      )
      break
    case 'yahuoku': {
      const rows = parse($('#__NEXT_DATA__').text())?.props?.pageProps?.initialState?.search?.items
        ?.listing?.items
      if (!Array.isArray(rows)) return empty(false)
      if (!rows.length) return empty(true)
      for (const r of rows) {
        const aid = clean(r.auctionId)
        if (!/^[a-z0-9]+$/i.test(aid)) continue
        const fee = int(r.currentPriceShippingFee)
        const auction = !r.isFixedPrice && !page.includes('closedsearch')
        const shipping = r.isFreeShipping
          ? 'Free'
          : fee == null
            ? 'BuyerPays'
            : r.currentPriceShippingFeeType === 'PREFECTURE'
              ? 'ByDestination'
              : 'Fixed'
        add(
          (aid.startsWith('z') || r.isFleamarketItem
            ? 'https://paypayfleamarket.yahoo.co.jp/item/'
            : 'https://auctions.yahoo.co.jp/jp/auction/') + aid,
          {
            name: clean(r.title),
            priceIncl: int(r.price),
            shipping,
            fee: shipping === 'Fixed' ? fee : null,
            stock: page.includes('closedsearch') ? 'Sold' : auction ? 'Auction' : 'Selling',
            bids: auction ? int(r.bidCount) : null,
            endsAt: auction ? r.endTime : null,
            seller: r.seller?.displayName?.includes('*') ? null : r.seller?.displayName,
            condition: r.itemCondition,
            image: strip(r.imageUrl),
          },
        )
      }
      break
    }
    case 'rakuma':
      cards('.item-box', (t, a, h) =>
        add(a('.link_search_title'), {
          name: t('.link_search_title'),
          priceIncl: yen(a('[data-content]:not([data-content=JPY])', 'data-content')),
          stock: h('[class*=sold]') ? 'Sold' : 'Selling',
          image: a('[data-original]', 'data-original'),
        }),
      )
      break
    case 'hardoff':
      cards('.itemcolmn_item', (t, a) =>
        add(a('[href*="/product/"]'), {
          name: join(t('.item-brand-name'), t('.item-name'), t('.item-code')),
          priceIncl: yen(t('.item-price-en')),
          image: a('img[alt][src^="http"]', 'src'),
          condition: a('[src*=rank]', 'alt')
            ? 'ランク ' + a('[src*=rank]', 'alt')?.toUpperCase()
            : null,
          stock: 'Selling',
          shipping: 'ByDestination',
        }),
      )
      break
    case 'treasure-factory':
      cards('.pj-search_item', (t, a) =>
        add(a('.cm-itemlist_itemcode_link'), {
          name: a('[alt]', 'alt') || t('.cm-itemlist_text'),
          priceIncl: yen(t('.cm-itemlist_price')),
          stock: 'Selling',
          shipping: 'ByDestination',
          image: publicUrl(a('[alt]', 'src'), page)?.replace(/\/(340|450)\//, '/1500/'),
        }),
      )
      break
    case 'bookoff':
      cards('.productItem', (t, a, h) =>
        add(a('.productItem__link'), {
          name: t('.productItem__title'),
          priceIncl: yen(t('.productItem__price')),
          image: a('img[alt]', 'src'),
          seller: 'ブックオフ オンライン',
          stock:
            h('.jsBtn-cart') || /残り|在庫あり/.test(t('.productItem__stock'))
              ? 'InStock'
              : 'OutOfStock',
          condition: t('').match(/中古|新品/)?.[0],
        }),
      )
      break
    case 'jmty':
      cards('.p-articles-list-item', (t, a) =>
        add(a('.p-item-title a'), {
          name: t('.p-item-title'),
          priceIncl: yen(t('.p-item-most-important')),
          image: a('.p-item-image', 'src'),
          stock: 'Selling',
          shipping: 'BuyerPays',
        }),
      )
      break
    case 'geo':
      cards('.itemList .sendDatalayer', (t, a) =>
        add(a(''), {
          name: t('.itemName'),
          priceIncl: yen(t('.sellPtnLeftPrice')),
          image: a('img[src*=eccdn]', 'src'),
          seller: 'ゲオ',
          condition: t('.labelSituation') || null,
        }),
      )
      break
    case 'komehyo':
      cards('.result-list .p-link--card', (t, a) =>
        add(a(''), {
          name: t('.p-link__txt--productsname'),
          priceIncl: taxed(t('.p-link__end .p-link__txt--price')),
          condition: t('.p-link__txt--rank').split('：')[1]?.trim(),
          image: a('[src]', 'src'),
          seller: 'KOMEHYO',
          stock: 'InStock',
        }),
      )
      break
    case 'mbok':
      cards('.item-box', (t, a, h, el) => {
        const bids = yen(el.find('.item-main-info__head p').eq(1).text())
        add(strip(a('.item-thumb')), {
          name: t('[itemprop=name]'),
          priceIncl: yen(t('[itemprop=lowPrice]')),
          image: a('[itemprop=image]', 'src'),
          seller: t('.owner-name').split('（')[0].trim() || null,
          shipping: h('.shipfree_icon') ? 'Free' : null,
          condition: h('.unused_icon') ? '新品または未使用品' : null,
          stock: bids == null ? null : 'Auction',
          bids,
        })
      })
      break
    case 'rakuten-books':
      cards('.rbcomp__item-list__item', (t, a) => {
        const get = (k: string) => t('.rbcomp__item-list__item__' + k)
        const href = strip(a('[href]'))
        add(href, {
          name: get('title'),
          priceIncl: get('price') === '無料' ? 0 : taxed(get('price') + get('tax')),
          seller: href?.includes('/rb/') ? '楽天ブックス' : null,
          image: strip(a('[src]', 'src')),
          stock: stock(get('stock')),
          shipping: t('').includes('送料無料') ? 'Free' : null,
        })
      })
      break
    case 'askul':
      cards('#itemRefineSearch-searchResultBody .m-itemcard', (t, a) =>
        add(strip(a('.m-itemcard_link')), {
          name: squish(a('.m-itemcard_link', 'title') || t('.m-itemcard_name')),
          seller: 'ASKUL',
          priceIncl: /[~〜～]/.test(t('.a-price_value'))
            ? null
            : taxed(t('.a-price_value') + t('.a-price_after')),
          image: publicUrl(a('.a-img_img', 'data-src') || a('.a-img_img', 'src'), page),
        }),
      )
      break
    case 'ksdenki':
      cards('.neoSwiperProd[data-keyword] .itemBlock', (t, a) =>
        add(a('.itemBlockName'), {
          name: join(
            ...['.itemMakerName', '.itemNameMain', '.itemModelNumName', '.itemColorName'].map(t),
          ),
          priceIncl: taxed(t('.itemBlockIncPrice') + t('.itemBlockIncInfo')),
          stock: stock(t('.itemStockInfo')),
          image: publicUrl(a('[src]', 'src'), page),
          seller: 'ケーズデンキ',
        }),
      )
      break
    case 'yodobashi':
      cards('.srcResultItem_block', (t, a, _h, el) =>
        add(a('[href^="/product/"]'), {
          name: squish(
            el
              .find('.pName')
              .first()
              .contents()
              .toArray()
              .map((e) => $(e).text())
              .join(' '),
          ),
          priceIncl: yen(t('.productPrice')),
          seller: 'ヨドバシ.com',
          stock: t('').includes('店頭でのみ販売') ? 'OutOfStock' : stock(t('.green') + t('.red')),
          points: yen(t('.goldPoint')),
          image: a('[src]', 'src'),
        }),
      )
      break
    case 'nojima':
      cards('.shouhinlist', (t, a) =>
        add(a('[href*="/commodity/"]'), {
          name: t('.textOverflowShohinmei'),
          priceIncl: yen(t('.price')),
          image: publicUrl(a('img.main', 'src'), page),
          seller: 'ノジマオンライン',
        }),
      )
      break
    case 'monotaro':
      cards('[data-ee-position][data-ee-product-code]', (t, a) =>
        add(a('[href*="/g/"]'), {
          name: t('[data-mtc="scn,name"]'),
          priceIncl: taxed(t('[class*="Price--Normal"]')),
          priceExcl: yen(a('', 'data-ee-price')),
          image: publicUrl(a('img[src*=images-monotaro]', 'src'), page),
          seller: 'モノタロウ',
        }),
      )
      break
    case 'digimart':
      cards('.itemSearchBlock.itemSearchListItem', (t, a) =>
        add(a('[href*="/DS"]'), {
          name: t('.ttl'),
          priceIncl: taxed(t('.price')),
          seller: t('.itemShopInfo'),
          condition: t('.state').replace(/\s+/g, '').replace(/[:：]/, ' '),
          image: publicUrl(a('img[src*="img.digimart"]', 'src'), page),
        }),
      )
      break
    case 'vivahome':
      cards('.product[data-pid]', (t, a) =>
        add(a('.pdp-link a'), {
          name: t('.pdp-link'),
          priceIncl: /[～~〜]/.test(t('.price')) ? null : taxed(t('.price')),
          stock: t('.arclands-onlyStore') ? 'OutOfStock' : null,
          seller: 'ビバホーム',
          image: publicUrl(a('.tile-image', 'src'), page),
        }),
      )
      break
    case 'tanomail':
      cards('.result-items_detail', (t, a, h, el) => {
        const href = strip(a('h2 a')),
          name = t('h2'),
          image = publicUrl(a('[src]', 'src'), page),
          seller = 'たのめーる'
        if (href?.includes('/variation/') && h('.variation-table td a[href*="/product/"]')) {
          el.find('.variation-table tr').each((_, tr) => {
            const link = $(tr).find('td a[href*="/product/"]').first()
            const rest = link
              .closest('td')
              .nextAll('td')
              .toArray()
              .map((e) => squish($(e).text()))
            const i = rest.findIndex((s) => s.includes('（税込）'))
            add(strip(link.attr('href')), {
              name: join(name, ...rest.slice(0, i)),
              priceIncl: taxed(rest[i] || ''),
              image,
              seller,
            })
          })
        } else
          add(href, {
            name,
            image,
            seller,
            priceIncl: href?.includes('/variation/') ? null : taxed(t('.detail-desc_price--price')),
            stock: stock(t('').split('在庫状況')[1] || ''),
          })
      })
      break
    case 'sofmap':
      cards('#change_style_list li', (t, a, h) => {
        const href = publicUrl(a('.product_name'), page)
        if (!href) return
        if (href.includes('/search_result.aspx')) {
          if (follow.length < 3) follow.push(parts(href))
          return
        }
        const rank = a('.usedrank', 'src')?.match(/_([^_.]+)\./)?.[1]
        add(href, {
          name: join(t('.brand'), t('.product_name')),
          priceIncl: taxed(t('.price')),
          stock: stock(t('.ic.stock')),
          seller: 'ソフマップ',
          condition: h('.item-type.used') && rank ? '中古ランク' + rank : null,
          image: publicUrl(a('img[src*="image.sofmap.com"]', 'src'), page),
        })
      })
      break
    default:
      for (const p of products($)) {
        const o = fromProduct(p, page)
        if (
          term.split(/\s+/).every((w) => contains(o.name, w)) &&
          o.url &&
          strip(o.url) !== strip(page)
        ) {
          add(o.url, {
            name: o.name,
            priceIncl: o.priceIncl,
            image: o.image,
            notes: ['汎用の読み取り。税込かどうかは未確認'],
          })
        }
      }
      return { offers, follow, zero: false }
  }
  const zero =
    !offers.length &&
    !follow.length &&
    (/見つかりませんでした|一致する商品はありません|該当する商品がありません|該当する投稿はありません|商品が見つかりません|全0件|に一致する商品はありません|該当する商品が見つかりません/.test(
      html,
    ) ||
      (id === 'geo' && html.includes('の検索結果')))
  return { offers, follow, zero }
}

function kakaku($: Dom, page: string, html: string): Listed {
  const offers: Offer[] = []
  const image = (key: string) =>
    key.startsWith('K')
      ? 'https://img1.kakaku.k-img.com/images/productimage/fullscale/' + key + '.jpg'
      : null
  if (page.includes('/shop/')) {
    $('[onclick*="shpname:"]').each((_, e) => {
      const src = $(e).attr('onclick')!
      const val = (k: string) => src.split(k + ":'")[1]?.split("'")[0] ?? ''
      const num = (k: string) => yen(src.split(k + ':')[1]?.match(/^\d+/)?.[0])
      const seller = val('shpname'),
        priceIncl = num('shpbid'),
        fee = num('shpshp')
      const href = publicUrl($(e).attr('href'), page)
      if (
        !href ||
        priceIncl == null ||
        offers.some((o) => o.seller === seller && o.priceIncl === priceIncl)
      )
        return
      const target = publicUrl(new URL(href).searchParams.get('Url'))
      const url =
        target &&
        !/https?(?:%25|%3a|:)|linksynergy|valuecommerce|afl\.rakuten|prf\.hn|a8\.net|kakaku\.com/i.test(
          target.slice(8),
        )
          ? target
          : href
      offers.push({
        url,
        seller,
        priceIncl,
        image: image(val('prdkey')),
        name: val('prdname'),
        points: num('shppnt'),
        shipping: fee == null ? null : fee === 0 ? 'Free' : 'Fixed',
        fee: fee || null,
      })
    })
    return { offers, follow: [], zero: false }
  }
  if (page.includes('/item/J'))
    return empty(
      false,
      [
        ...new Set(
          [...html.matchAll(/var prdlprc(K\d+)/g)].map(
            (m) => 'https://kakaku.com/item/' + m[1] + '/shop/',
          ),
        ),
      ].slice(0, 3),
    )
  $('.p-resultItem').each((_, e) => {
    const el = $(e),
      url = el.find('.p-item_name a').attr('href')
    if (!url?.startsWith('https://kakaku.com/item/')) return
    offers.push({
      url,
      name: squish(el.find('.p-item_maker').text() + ' ' + el.find('.p-item_name').text()),
      priceIncl: yen(el.find('.p-item_priceNum').text()),
      image: image(url.split('/')[4]),
    })
  })
  return {
    offers,
    follow: offers.slice(0, 1).map((o) => (o.url.includes('/item/K') ? o.url + 'shop/' : o.url)),
    zero:
      !offers.length && /ksearch\/jump|見つかりませんでした|該当する製品はありません/.test(html),
  }
}
