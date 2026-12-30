// Haskell 版と同じ入力で、画面の比較・絞り込みに使う値を照合する。
// 一覧の順序・件数、0件、続きの URL も照合。CLI 専用の recall は対象外。
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import test from 'node:test'
import { channels, decodeBody, searchUrl } from './core.ts'
import { list } from './list.ts'
import { item, missing } from './item.ts'

const read = (p) => readFileSync('engine/test/' + p)
const inputs = [
  ...read('Main.hs')
    .toString()
    .matchAll(
      /(list|item)Golden "([^"]+)" "([^"]+)" (?:"([^"]+)"|\(searchUrl \w+ "([^"]+)" "([^"]+)"\))(?: (\d+))?/g,
    ),
]
test('Haskell 側に追加された例も検査する', () => {
  const paths = readdirSync('engine/test/golden', { recursive: true }).filter(
    (p) => p.endsWith('.json') && !p.startsWith('recall-'),
  )
  assert.deepEqual(
    inputs.map(([, , site, file]) => site + '/' + file + '.json').sort(),
    paths.sort(),
  )
})

const fields = ['name', 'priceIncl', 'priceExcl', 'seller', 'condition', 'points', 'image']
function expected(o) {
  const obj = Object.fromEntries(fields.map((k) => [k, o[k].value]))
  return {
    ...obj,
    url: new URL(o.url).href,
    stock: o.stock.value?.tag ?? null,
    bids: o.stock.value?.bids ?? null,
    endsAt: o.stock.value?.endsAt || null,
    shipping: o.shipping.value?.tag ?? null,
    fee: o.shipping.value?.tag === 'Fixed' ? o.shipping.value.contents : null,
    threshold: o.shipping.value?.tag === 'FreeOver' ? o.shipping.value.contents : null,
    buy: o.buy.value?.tag ?? null,
  }
}
function observed(o) {
  const keys = [...fields, 'bids', 'endsAt', 'stock', 'shipping', 'fee', 'threshold', 'buy']
  return { ...Object.fromEntries(keys.map((k) => [k, o[k] ?? null])), url: o.url }
}
for (const [, type, id, file, target, template, term, code] of inputs) {
  const key = id + '/' + file
  test(key, () => {
    const c = channels.find((c) => c.id === id)
    const url = target || searchUrl(c, template, term)
    const html = decodeBody(read('fixtures/' + key + '.html'))
    const gold = JSON.parse(read('golden/' + key + '.json'))
    if (type === 'item') {
      const got = item(c, url, html)
      assert.deepEqual(observed(got), expected(gold.offer))
      assert.equal(missing(got).length === 0, gold.confirmation.tag === 'Confirmed')
    } else {
      const got = list(c, url, html, +code, 'WH-1000XM5')
      assert.equal(got.zero, gold.zero)
      assert.deepEqual(got.follow, gold.follow)
      assert.deepEqual(got.offers.map(observed), gold.offers.map(expected))
    }
  })
}
