import { clean, int, yen, imageUrl, type Channel, type Reading } from './core.ts'
import { load } from './dom.ts'
import { fromProduct, parse, products, squish, stock, strip } from './html.ts'

export function missing(o: Reading) {
  return [
    !o.name && '名前',
    o.priceIncl == null && '税込価格',
    (!o.shipping || o.shipping === 'ShipUnknown') && '送料',
    !o.stock && '在庫',
    !o.seller && '販売者',
    !o.image && '画像',
    !o.buy && '購入の入口',
    !o.adapter && '専用の読み取り',
  ].filter(Boolean)
}

// JSON-LD → Product の範囲の microdata → OGP。購入の入口は専用の読み方で確かめる。
export function item(c: Channel, url: string, html: string): Reading {
  const $ = load(html)
  const next = parse($('#__NEXT_DATA__').text())?.props
  const p = products($)[0] ?? {}
  const ld = fromProduct(p, url)
  const micro = $('[itemscope][itemtype$="/Product"]').first()
  const prop = (k: string) => {
    const el = micro.find('[itemprop="' + k + '"]').first()
    return el.attr('content') || el.attr('href') || el.attr('src') || el.text().trim()
  }
  const og = (k: string) => $('meta[property="og:' + k + '"]').attr('content')
  $('script,style,noscript').remove()
  const t = (sel: string) => squish($(sel).first().text())
  const exists = (sel: string) => !!$(sel).length
  const body = $.root().text().normalize('NFKC').replace(/\s+/g, '')
  const o: Reading = {
    ...ld,
    url,
    adapter: true,
    name: ld.name || prop('name') || og('title') || null,
    image: ld.image || prop('image') || og('image') || null,
    priceIncl: ld.priceIncl ?? yen(prop('price')),
    stock: ld.stock ?? stock(prop('availability')),
  }
  const cart = (sel: string) => {
    const el = $(sel).first()
    o.buy = el.length
      ? o.stock === 'OutOfStock' || el.is('[disabled],.disabled,[aria-disabled=true]')
        ? 'BuyDisabled'
        : 'BuyActive'
      : null
  }
  const fixed = (n: number | null) => {
    if (n != null) {
      o.shipping = n === 0 ? 'Free' : 'Fixed'
      o.fee = n || null
    }
  }
  const taxed = (s: string) => (s.includes('税込') ? yen(s) : null)
  const id = c.adapter
  switch (id) {
    case 'rakuten': {
      const field = (k: string) =>
        parse(
          html.match(new RegExp('"' + k + '"\\s*:\\s*(true|false|"(?:[^"\\\\]|\\\\.)*")'))?.[1] ??
            '',
        )
      o.name = o.name?.replace(/｜[^｜]*$/, '')
      if (field('taxIncluded') === false) {
        o.priceExcl = o.priceIncl
        o.priceIncl = null
      }
      o.shipping =
        field('postageIncluded') === true
          ? 'Free'
          : field('postageIncluded') === false
            ? 'ByDestination'
            : null
      o.seller = field('shopName')
      o.condition = field('itemCondition')
      const active = field('displayNormalCartButton')
      o.buy = active == null ? null : active ? 'BuyActive' : 'BuyDisabled'
      break
    }
    case 'yahoo-shopping': {
      const pp = next?.pageProps,
        v = pp?.item
      if (!v) break
      o.name = v.name ?? o.name
      o.priceIncl = int(v.applicablePrice)
      o.seller = pp.seller?.name
      o.condition = v.usedConditionText ?? v.usedCondition
      o.points = int(pp.point?.totalPoint)
      if (pp.postage?.isPostageFree) o.shipping = 'Free'
      else if (pp.postage?.fee > 0) fixed(int(pp.postage.fee))
      else o.shipping = 'ByDestination'
      if (v.stock?.isAvailable === false || v.stock?.quantity === 0) o.stock = 'OutOfStock'
      else if (v.stock?.quantity > 0 || v.stock?.isAvailable) o.stock = 'InStock'
      if (pp.cartButton?.displayState)
        o.buy = pp.cartButton.displayState === 'Active' ? 'BuyActive' : 'BuyDisabled'
      break
    }
    case 'yahuoku': {
      const v = next?.pageProps?.initialState?.item?.detail?.item
      if (!v) break
      o.name = v.title ?? o.name
      o.priceIncl = int(v.taxinPrice ?? v.price)
      o.seller = v.seller?.displayName
      o.condition = v.conditionName
      o.image = v.img?.[0]?.image ?? o.image
      o.stock = v.status === 'open' ? 'Auction' : v.status ? 'Sold' : null
      o.bids = int(v.bids)
      o.endsAt = v.endTime
      o.buy = v.status === 'open' ? 'BuyActive' : 'BuyDisabled'
      o.shipping =
        v.chargeForShipping === 'seller'
          ? 'Free'
          : v.chargeForShipping === 'winner'
            ? v.shipping?.methods?.length
              ? 'ByDestination'
              : 'BuyerPays'
            : null
      break
    }
    case 'paypayfleamarket': {
      const status = next?.initialState?.itemsState?.items?.item?.status
      const sold = status === 'SOLD' || /売り切れました|SOLD OUT/.test(body)
      const buy =
        exists('[href$="/order"]') || (status === 'OPEN' && body.includes('この商品をアプリで見る'))
      o.stock = sold
        ? 'Sold'
        : status === 'OPEN' || buy
          ? 'Selling'
          : status
            ? 'OutOfStock'
            : o.stock
      o.buy = sold ? 'BuyDisabled' : buy ? 'BuyActive' : null
      o.image = strip(o.image ?? '')
      o.seller = t('a[href*="/user/"]').split('（')[0] || null
      if (/ItemDetail__ShippingFreeLabel|送料無料/.test(html)) o.shipping = 'Free'
      break
    }
    case 'rakuma': {
      const sold = /SOLD OUT|sold-out/.test(html)
      o.stock = sold ? 'Sold' : exists('.btn_buy') ? 'Selling' : null
      o.buy = sold ? 'BuyDisabled' : o.stock ? 'BuyActive' : null
      o.shipping = exists('.postage-included')
        ? 'Free'
        : body.includes('着払い')
          ? 'BuyerPays'
          : null
      break
    }
    case 'hardoff':
      o.priceExcl = o.priceIncl
      o.priceIncl = taxed(t('.product-detail-price__main') + t('.product-detail-price__sub'))
      o.name = [p.brand?.name ?? p.brand, o.name, t('.product-detail-num').split('：').at(-1)]
        .filter(Boolean)
        .join(' ')
      o.seller = t('.product-detail-store__name') || o.seller
      o.shipping = 'ByDestination'
      o.condition = $('[alt$=" RANK"]').first().attr('alt') ?? null
      cart('.product-detail-cart-btn,#cartIn')
      if (!o.buy && body.includes('カートに入れる')) o.buy = 'BuyActive'
      break
    case 'treasure-factory':
      o.priceExcl = o.priceIncl
      o.priceIncl = yen(t('.pj-item_detail_pricetext'))
      o.shipping = 'ByDestination'
      o.image = o.image?.replace(/\/(340|450)\//, '/1500/')
      cart('#item-cartbutton')
      break
    case 'jmty': {
      const pp = next?.pageProps,
        a = pp?.articleResults?.article
      if (!a) break
      o.name = a.title
      o.priceIncl = int(a.par_category_items?.price) ?? yen(a.important_field)
      o.stock = a.closed || a.destroyed ? 'Sold' : 'Selling'
      o.image = pp.ogImage || o.image
      o.seller = pp.articleResults.post_user?.name
      o.buy = o.stock === 'Sold' ? 'BuyDisabled' : body.includes('問い合わせ') ? 'BuyActive' : null
      o.shipping = a.delivery_option_for_online_purchase?.by_seller ? 'ShipUnknown' : 'BuyerPays'
      break
    }
    case 'bookoff':
      o.seller = 'ブックオフ オンライン'
      if (/1,800円以上のご?注文で送料無料/.test(body)) o.shipping = 'ShipUnknown'
      cart('.jsBtn-cart')
      break
    case 'monotaro':
      o.seller = 'モノタロウ'
      o.stock = null
      o.priceIncl = taxed(t('[data-e2e=item_info] [class*=TaxIncluded]'))
      o.priceExcl = yen(t('[data-e2e=item_info] [class*=TaxExcluded]'))
      cart('button:contains("バスケットに入れる")')
      break
    case 'nojima':
      o.seller = 'ノジマオンライン'
      o.priceIncl = taxed(t('.pricenew'))
      cart('[alt="カートに入れる"]')
      break
    case 'digimart':
      o.name = t('.itemDetailIntro h1') || o.name
      o.seller = t('.itemShopInfo') || o.seller
      o.condition = t('.state').replace(/\s+/g, '').replace(/[:：]/, ' ') || null
      o.priceIncl = taxed(t('p.price'))
      o.shipping = 'ShipUnknown'
      cart('.track-cart-add-button')
      break
    case 'aupay': {
      const info = next?.pageProps?.initialState?.itemDetails?.itemPageInfo,
        v = info?.itemInfo
      if (!v) break
      o.name = v.itemTitle
      o.priceIncl = v.taxTypes?.isInclusiveTax ? int(v.currentPrice) : null
      if (v.taxTypes?.isExclusiveTax) o.priceExcl = int(v.currentPrice)
      o.seller = info.shopSummaryInfo?.shopName ?? v.shopNameForCell
      o.image = v.productImageUrls?.[0] || o.image
      o.stock =
        v.remainingItemCount === 0 ||
        v.isStatusOpen === false ||
        v.itemStatus?.isShopClose ||
        v.itemStatus?.isItemNotFound
          ? 'OutOfStock'
          : v.remainingItemCount > 0
            ? 'InStock'
            : null
      break
    }
    case 'lohaco': {
      o.name = t('h1')
      const main = body.slice(body.indexOf(o.name.normalize('NFKC').replace(/\s+/g, '')))
      o.seller = main.match(/この商品は(.{1,100}?)が販売/)?.[1]
      o.priceIncl = yen(main.match(/[\d,]+円\(税込\)/)?.[0])
      const fees = main.match(/([\d,]+)円\(税込\)以上で基本配送料([\d,]+)円/)
      if (fees) {
        o.shipping = 'FreeOver'
        o.threshold = [yen(fees[1])!, yen(fees[2])!]
      }
      o.stock = stock(main.slice(0, 500))
      cart('button:contains("カートに入れる")')
      break
    }
    case 'buyma': {
      const info = t('#priceWrap .info_box_wrap')
      o.seller = t('.js-itemdetail-shopper-name')
      o.name = t('#item_h1') || o.name
      o.priceIncl = /関税負担なし|関税込/.test(info)
        ? (yen(t('#abtest_display_pc')) ?? o.priceIncl)
        : null
      o.shipping = /送料込|送料無料/.test(info) ? 'Free' : null
      cart('#js-add-cart-action')
      break
    }
    default: {
      const buttons: Record<string, string> = {
        loft: 'span:contains("カートに入れる"),button:contains("カートに入れる"),a:contains("カートに入れる")',
        francfranc: '.js-add-to-cart',
        unico: '#unico-cart-button',
        kohnan: '[href^="/shop/cart/cart.aspx?goods="]',
        dinos: '.box-cart-btn',
        japanet: '[alt="カートに入れる"]',
        iosys: '.btn-danger:contains("カートに入れる")',
        cainz: '#addToCartProductDetailPage :contains("カートに入れる")',
        costco: 'button:contains("カートに入れる")',
        sofmap: '[name=cart_in_button]',
        hands: '#item-info .modButton.order',
        ishibashi: '.cart-button',
        cado: '.product-form__cart-submit',
        okoku: '#AddToCart',
        akachan: '[value="買い物かごに入れる"]',
        locondo: '.cartin',
        wonderrex: '.product-form__add-button',
        ikea: '',
      }
      if (!Object.hasOwn(buttons, id)) {
        o.adapter = false
        break
      }
      o.seller ||= id === 'cado' ? 'cado' : c.name
      if (id !== 'costco' && id !== 'wonderrex' && o.priceIncl != null) {
        const n = o.priceIncl,
          amount = '(?:' + n + '|' + n.toLocaleString('en-US') + ')'
        if (
          !new RegExp(
            '(?:^|[^0-9,.])' +
              amount +
              '円?\\(?(消費)?税込|税込\\)?(?:価格)?[:¥]?' +
              amount +
              '(?![0-9,.])',
          ).test(body)
        )
          o.priceIncl = null
      }
      if (buttons[id]) cart(buttons[id])
      const limits: Record<string, [number, string]> = {
        francfranc: [5000, '5,000円(税込)以上の場合、送料無料'],
        kohnan: [7700, '7,700円(税込)以上ご購入'],
        cainz: [5000, '5,000円以上ご注文で基本送料無料'],
        hands: [5000, '5,000円(税込)以上で送料無料'],
      }
      const fees: Record<string, RegExp> = {
        dinos: /基本配送料:¥?([\d,]+)/,
        japanet: /\(送料([\d,]+)/,
        iosys: /基本送料は([\d,]+)/,
        sofmap: /送料[:¥]?([\d,]+)/,
        ishibashi: /配送料:¥?([\d,]+)/,
      }
      if (fees[id]) fixed(yen(body.match(fees[id])?.[1]))
      if (id === 'hands') {
        o.name = t('h1.title') || o.name
        o.stock = stock(t('#item-info .stockStatus'))
        o.priceIncl = taxed(
          t('#item-info .price .normal .include') || t('#item-info .price .include'),
        )
        o.priceExcl = yen(
          t('#item-info .price .normal .exclude') || t('#item-info .price .exclude'),
        )
      }
      if (limits[id] && body.includes(limits[id][1]))
        o.shipping = (o.priceIncl ?? 0) >= limits[id][0] ? 'Free' : 'ShipUnknown'
      if (id === 'unico' && body.includes('配送料はお届けするエリアごと'))
        o.shipping = 'ByDestination'
      if (id === 'akachan' && body.includes('5,500円')) {
        const fee = yen(body.match(/一般商品[^\d]{0,20}([\d,]+)円/)?.[1])
        if (fee != null) {
          o.shipping = 'FreeOver'
          o.threshold = [5500, fee]
        }
      }
      if (
        id === 'cado' &&
        body.includes('4,000円(税込)以上のご購入で送料無料') &&
        body.includes('送料は一律550円')
      ) {
        o.shipping = 'FreeOver'
        o.threshold = [4000, 550]
      }
      if (id === 'costco' && o.priceIncl != null)
        o.notes = ['販売店の価格表示の決まりに基づく税込価格']
      if (id === 'costco' && body.includes('通常配送料込み')) o.shipping = 'Free'
      if (id === 'locondo') o.seller = t('.related_shopLink a') || o.seller
      if (id === 'ishibashi')
        o.condition = $('.im-product-rank').attr('data-name')?.trim() || o.condition
      if (id === 'okoku') o.condition = t('.c_main-product__rank-line') || o.condition
      if (id === 'wonderrex')
        o.condition =
          clean($('.rte').text().replace(/\s+/g, '').split('状態ランク')[1]?.split('付')[0], 40) ||
          o.condition
    }
  }
  o.name = squish(clean(o.name).replaceAll('&amp;', '&')) || null
  o.seller = clean(o.seller, 100) || null
  o.condition = clean(o.condition, 100) || null
  o.image = imageUrl(o.image, url)
  return o
}
