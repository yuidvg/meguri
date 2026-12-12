---
name: meguri web
description: 全販路の売り物を、同じ形のカードで見比べる画面
colors:
  ink: "#14181f"
  ink-2: "#434d5c"
  muted: "#5d6675"
  line: "#e2e5eb"
  line-strong: "#b0b8c5"
  surface: "#ffffff"
  panel: "#f5f6f9"
  accent: "#1d4fd7"
  accent-hover: "#163eb0"
  accent-soft: "#e9f0fe"
  warn: "#824e00"
  warn-soft: "#fff5de"
  danger: "#b02016"
  danger-soft: "#feefed"
typography:
  body:
    fontFamily: "system-ui, 'Hiragino Sans', 'Noto Sans JP', 'Yu Gothic UI', sans-serif"
    fontSize: "14px"
    fontWeight: 400
  small:
    fontSize: "13px"
  caption:
    fontSize: "12px"
  input:
    fontSize: "16px"
  price:
    fontSize: "20px"
    fontWeight: 600
rounded:
  tag: "4px"
  control: "6px"
  field: "8px"
  card: "10px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "20px"
  xl: "32px"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.surface}"
    rounded: "{rounded.field}"
    padding: "11px 16px"
  button-primary-hover:
    backgroundColor: "{colors.accent-hover}"
  button-quiet:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    rounded: "{rounded.control}"
    padding: "6px 10px"
  card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.card}"
  chip:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.ink-2}"
    rounded: "{rounded.control}"
    padding: "4px 9px"
---

## Overview

道具として使う画面（Operate）。利用者の指定は「クリーンな感じ」。白い面に、売り物の写真と額だけが目立つようにする。飾りは置かない。値の出どころは `web/frontend/src/UI/Theme.elm`（色・文字・間隔）と `web/frontend/static/site.css`（ブラウザの側の面）。

## Colors

- 面は2つ：内容の面（`surface`）と、絞り込みの欄・帯のための少し冷たい灰色（`panel`）。
- 文字は3段：`ink`（名前・額）、`ink-2`（補足）、`muted`（一覧の値・件数）。どれも白と灰色の面の上で 4.5:1 以上。
- 差し色は `accent` の青1つ。主な操作（探す）、選んでいる状態（チェック）、リンク、「購入ページで確認済」の印にだけ使う。
- `warn` は「訳あり」「一部だけ確認」「解釈しなかった理由」、`danger` は検索の失敗にだけ使う。

## Typography

- 書体はシステムのサンセリフ1つ。見出し用の別の書体は持たない。
- 大きさは 12・13・14・16・20px の5段で固定（画面の幅で変えない）。
- 額と件数は、桁のそろう数字（tabular-nums）。

## Layout

- 上に検索窓、その下に解釈した条件、左に絞り込み（236px）、右にカードの格子。幅 900px 未満では、絞り込みはボタンで開く。
- カードは幅をそろえた格子（最小 208px、狭い画面では 150px）。カードの中の行（販路・名前2行・額・送料・状態・確認）は、どのカードでも同じ高さに置く。
- 内容の幅は 1560px まで。

## Elevation & Depth

影は使わない。面の区切りは、1px の境界（`line`）か、面の色の違いで付ける。

## Shapes

角の丸みは、札 4px・小さな操作 6px・入力欄と主ボタン 8px・カードと帯 10px。

## Components

- カード：1px の境界。カーソルを乗せると境界が `line-strong` になる（150ms）。カード全体が、売り物のページへのリンク（新しいタブ）。
- チェック：16px の角丸の箱。入っているときは `accent` の地に白いチェック。
- 並べ替え：`panel` の地に、選んでいる方だけ白い面。
- フォーカス：`accent` の境界と、`accent-soft` の 3px の輪。
- アイコンは、線 1.75 の自前の SVG（`UI.Icon`）。絵文字や記号の文字で代用しない。

## Do's and Don'ts

- 色・大きさ・間隔は `UI.Theme` の値を使う。画面のコードに数字の色を書かない。
- 額の欄の形を、販路によって変えない。
- 影・グラデーション・飾りの動きを足さない。
- 分からない値を、それらしい値で埋めない（「価格を読めなかった」「送料?」と出す）。
