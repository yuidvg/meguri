import { test } from 'node:test'
import assert from 'node:assert/strict'
import { interpret, conclude } from './ai.ts'

const asked = 'WH-1000XM5 中古 3万円以下'
const plan = {
  terms: ['WH-1000XM5'],
  market: 'UsedOnly',
  minPrice: null,
  maxPrice: 30000,
  has: [],
  lacks: [],
  smart: asked,
}
const fake = (response) => ({ run: async () => ({ response }) })
test('解釈の JSON を検証。検索語だけを抜き出す', async () => {
  const value = {
    terms: ['WH-1000XM5'],
    market: 'used',
    min_price: null,
    max_price: 30000,
    has: [],
    lacks: [],
    url: 'https://evil.example',
  }
  for (const data of [value, JSON.stringify(value)])
    assert.deepEqual((await interpret(asked, fake(data), 'prompt')).plan, plan)
})
test('AI の上限、解釈失敗、不正な market では検索語と明示された条件を使う', async () => {
  for (const ai of [
    undefined,
    {
      run: async () => {
        throw new Error('secret')
      },
    },
    fake('invalid'),
    fake({ market: 'both' }),
  ]) {
    const result = await interpret(asked, ai, 'prompt')
    assert.deepEqual(result.plan, plan)
    assert.equal(result.by, null)
    assert.doesNotMatch(result.note, /secret/)
  }
})
test('結論はモデルの出した URL ではなく画面の候補を参照する', async () => {
  const findings = [
    { name: '候補', url: 'https://store.example/item', priceIncl: 10000, siteName: '店' },
  ]
  const res = await conclude(
    { asked, findings, plan },
    fake({ text: '説明', first: 1, second: 99 }),
  )
  assert.deepEqual(
    res.paragraphs.flat().filter((p) => 'Mention' in p),
    [{ Mention: findings[0].url }],
  )
  const invalid = await conclude(
    { asked, findings, plan },
    fake({ text: 'https://evil.example/', first: 0 }),
  )
  assert.doesNotMatch(JSON.stringify(invalid), /evil/)
})
