import test from 'node:test'
import assert from 'node:assert/strict'
import {
  channels,
  publicUrl,
  decodeBody,
  searchUrl,
  yen,
  widen,
  total,
  checked,
  matches,
  classify,
} from './core.ts'
import { missing } from './item.ts'
import { list } from './list.ts'

for (const url of [
  'javascript:alert(0)',
  'https://localhost./',
  'http://127.1/',
  'http://0x7f.0.0.1',
  'https://[::1]',
  'http://172.16.1.2',
  'https://192.168.0.1',
  'https://example.org@10.0.0.1',
  'http://foo.local/',
  'file:///foo',
  'https://10.2.1.3\\@abc.com/',
]) {
  test('内部ホスト・危険な URL を除く ' + url, () => assert.equal(publicUrl(url), null))
}
test('検索語を URL の一部としてだけ使う', () => {
  for (const c of channels)
    for (const t of [c.new, c.used].filter(Boolean)) {
      const u = new URL(searchUrl(c, t, '//localhost?a=1&b=2#foo'))
      assert.equal(u.origin, new URL(t).origin)
      assert.equal(u.hash, '')
      assert.equal(u.searchParams.has('b'), false)
    }
})
test('日本語の往復', () => {
  for (const enc of ['ShiftJis', 'Cp932', 'EucJp', 'Utf8']) {
    const bytes = Buffer.from(
      searchUrl({ enc }, '{q}', '椅子').replace(/%(..)/g, (_, hex) =>
        String.fromCharCode(parseInt(hex, 16)),
      ),
      'latin1',
    )
    assert.equal(decodeBody(bytes, 'charset=' + enc), '椅子')
  }
})
test('検索の幅', () => {
  assert.deepEqual(widen('NA-LX127C 右'), { term: 'NA-LX127 右', has: ['NA-LX127C'] })
  assert.equal(widen('WH-1000XM5'), null)
})
test('税込と送料が判明したときだけ合計', () => {
  assert.equal(total({ priceIncl: 1000, shipping: 'Free' }), 1000)
  assert.equal(total({ priceIncl: 1000, shipping: 'Fixed', fee: 150 }), 1150)
  assert.equal(total({ priceIncl: 1000, shipping: 'FreeOver', threshold: [1000, 500] }), 1000)
  assert.equal(total({ priceIncl: 999, shipping: 'FreeOver', threshold: [1000, 500] }), 1499)
  for (const shipping of [null, 'ShipUnknown', 'BuyerPays', 'ByDestination'])
    assert.equal(total({ priceIncl: 123, shipping }), null)
  assert.equal(total({ priceExcl: 1000, shipping: 'Free' }), null)
})
test('価格', () => {
  for (let n = 0; n < 1e8; n += 97383)
    assert.equal(yen('￥' + n.toLocaleString('ja-JP-u-nu-fullwide')), n)
  assert.equal(yen('未定'), null)
})
test('検索の条件と上限', () => {
  const ok = {
    terms: [' XM5 ', 'XM5'],
    market: 'AnyMarket',
    minPrice: 100,
    maxPrice: 300,
    has: ['XM5'],
    lacks: ['ケース'],
    smart: null,
  }
  assert.deepEqual(checked(ok).terms, ['XM5'])
  for (const change of [
    { terms: [] },
    { terms: [' '] },
    { terms: ['a', 'b', 'c', 'd'] },
    { minPrice: -1 },
    { maxPrice: 1.1 },
    { market: 'all' },
    { has: ['a', 1] },
  ]) {
    assert.throws(() => checked({ ...ok, ...change }))
  }
  assert.equal(matches(ok, { name: 'ＸＭ-５', priceIncl: 100 }), true)
  assert.equal(matches(ok, { name: 'XM 5 ケース' }), false)
  assert.equal(matches(ok, { name: 'XM5', priceIncl: 301 }), false)
})
test('枠と在庫の優先順位', () => {
  assert.equal(classify({ stock: 'Sold', name: '訳あり' }, 'Used'), 'Gone')
  assert.equal(classify({ stock: 'Auction', name: 'ジャンク' }, 'Used'), 'Bidding')
  assert.equal(classify({ name: '部品取り' }, 'New'), 'Flawed')
  assert.equal(classify({ condition: '新品' }, 'Used'), 'BuyNow')
  assert.equal(classify({ name: '中古' }, 'New'), 'Secondhand')
})
test('確認に必要な7項目を満たすか', () => {
  const full = {
    name: 'x',
    priceIncl: 0,
    shipping: 'Free',
    stock: 'InStock',
    seller: 's',
    image: 'https://example.com/x',
    buy: 'BuyActive',
    adapter: true,
  }
  assert.deepEqual(missing(full), [])
  for (const key of Object.keys(full)) assert.ok(missing({ ...full, [key]: null }).length)
  assert.ok(missing({ ...full, shipping: 'ShipUnknown' }).length)
})
test('汎用一覧はおすすめを除く', () => {
  const html =
    '<script type="application/ld+json">' +
    JSON.stringify({
      '@type': 'ItemList',
      itemListElement: ['XM5', 'XM4'].map((name) => ({
        '@type': 'Product',
        name,
        url: 'https://example.com/' + name,
      })),
    }) +
    '</script>'
  assert.equal(list({ id: 'other' }, 'https://example.com/', html, 200, 'xm5').offers.length, 1)
})
test('検索結果自身や円以外の価格を商品と支払額に混ぜない', () => {
  const page = 'https://example.org/list?q=XM5'
  const html =
    '<script type="application/ld+json">' +
    JSON.stringify(
      ['list', 'product'].map((url) => ({
        '@type': 'Product',
        url,
        name: 'XM5',
        offers: { price: 100, priceCurrency: 'USD' },
      })),
    ) +
    '</script>'
  const { offers } = list({ id: 'other' }, page, html, 200, 'XM5')
  assert.equal(offers.length, 1)
  assert.equal(offers[0].priceIncl, null)
})
test('不正な価格の範囲と空のパス要素を断る', () => {
  const p = {
    terms: ['XM5'],
    market: 'AnyMarket',
    minPrice: 1,
    maxPrice: 0,
    has: [],
    lacks: [],
    smart: null,
  }
  assert.throws(() => checked(p))
  assert.throws(() => checked({ ...p, terms: ['..'], minPrice: null }))
})
test('ジモティーの受付終了投稿を除外', () => {
  const card = (n) =>
    '<div class="p-articles-list-item"><div class="p-item-title"><a href="/' +
    n +
    '">商品' +
    n +
    '</a></div></div>'
  const res = list(
    { adapter: 'jmty' },
    'https://jmty.jp/',
    card(1) + '<h2>受付終了投稿一覧</h2>' + card(2),
    200,
    '商品',
  )
  assert.deepEqual(
    res.offers.map((o) => o.name),
    ['商品1'],
  )
})
