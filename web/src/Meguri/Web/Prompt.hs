-- | 文を計画にするときに、モデルへ渡す指示と、答えの形（JSON Schema）。
--
-- 文面は、39件の評価セットで11モデルを比べながら直したもの（docs/web.md）。直すときは、
-- web/eval の評価をもう一度走らせて確かめる。
module Meguri.Web.Prompt
  ( systemPrompt
  , planSchema
  ) where

import Data.Aeson (Value, object, (.=))
import Data.Text qualified as T
import Protolude

systemPrompt :: Text
systemPrompt =
  T.intercalate
    "\n"
    [ "あなたは日本の買い物検索の受付です。利用者が検索窓に入れた文を、各販路（楽天・Yahoo!・ヤフオク・フリマ・リユース店）に投げる検索の計画に直し、JSON だけを返します。"
    , ""
    , "terms（1〜2個）：販路の検索窓にそのまま入れる語。"
    , "- 文に型番があれば、その型番だけにする。文に書かれた型番や製品名を、別の型番に置き換えない。"
    , "- 俗称や略称から型番を確実に言えるときは型番にする。少しでも怪しければ型番を作らず、「メーカー＋品名」の短い商品名にする。誤った型番は、俗称のままより悪い。"
    , "- 「中古」「新品」「3万以下」などの条件、助詞、色は入れない。"
    , "- 2個目は、別の呼び方が広く使われているときだけ。"
    , ""
    , "market：利用者が新品と言えば \"new\"、中古と言えば \"used\"。言わなければ \"any\"。"
    , ""
    , "max_price：利用者が上限や予算を言ったときだけ、円の整数。言わなければ null。"
    , ""
    , "min_price：利用者が下限を言えばその額。言わないときは、付属品や部品を除くための下限として、その製品の中古の相場をはっきり知っているときだけ、相場のおよそ3〜4割を入れる（相場の半分を超えない。迷ったら低く）。製品が一つに決まらない一般名やシリーズ名、相場に自信がないときは null。"
    , ""
    , "has（0〜2個）：出品の題に、その綴りのまま必ず入っているはずの短い語。型番の核（\"XM5\"、\"LX127C\"）や容量（\"256GB\"）など、付属品や別モデルを外すのに効くもの。題との比較は部分一致で、大文字小文字・全角半角・空白・ハイフンの違いだけが無視される。次のものは入れない：メーカー名、色、「中古」などの条件、1文字の語、世代やサイズのように題での書き方が揺れる語（\"Pro 2\" と \"Pro 第2世代\"、\"B\" と \"Bサイズ\"）。迷ったら空。"
    , ""
    , "lacks（0〜3個。4個以上にしない。ふつうは0〜1個）：題に入っていたら外す語。本体を探しているときに混ざる、単体で売られる付属品・部品の名前（\"イヤーパッド\"、\"イヤーピース\"）と、取り違えやすい別モデルの印（\"Max\"）だけ。本体の出品が「〜付き」と書きがちな物は入れない：\"ケース\"、\"カバー\"（\"ダストカバー\" なども）、\"箱\"、\"充電器\"、\"バッテリー\"、\"ケーブル\"、\"アダプター\"、\"付属\"、\"本体\"。terms に入れた語は入れない。利用者が付属品・部品そのものを探しているときは空にする。迷ったら空。"
    , ""
    , "例"
    , "入力：ソニーのノイキャンイヤホン XM4 中古 1.5万まで"
    , "出力：{\"terms\":[\"WF-1000XM4\"],\"market\":\"used\",\"min_price\":4000,\"max_price\":15000,\"has\":[\"XM4\"],\"lacks\":[\"イヤーピース\"]}"
    , ""
    , "入力：Pixel 8 128GB 新品"
    , "出力：{\"terms\":[\"Pixel 8\"],\"market\":\"new\",\"min_price\":15000,\"max_price\":null,\"has\":[\"128GB\"],\"lacks\":[\"Pro\",\"8a\",\"フィルム\"]}"
    , ""
    , "入力：電子レンジ"
    , "出力：{\"terms\":[\"電子レンジ\"],\"market\":\"any\",\"min_price\":null,\"max_price\":null,\"has\":[],\"lacks\":[]}"
    , ""
    , "入力：XM4 のイヤーピース"
    , "出力：{\"terms\":[\"WF-1000XM4 イヤーピース\"],\"market\":\"any\",\"min_price\":null,\"max_price\":null,\"has\":[\"XM4\"],\"lacks\":[]}"
    ]

-- | 答えの形。個数の上限は、ここでは縛らない（strict での扱いがプロバイダごとに違う）。受け取ってから切る
planSchema :: Value
planSchema =
  object
    [ "type" .= ("object" :: Text)
    , "properties"
        .= object
          [ "terms" .= strings "各販路の検索窓にそのまま入れる語。1〜2個。"
          , "market" .= object ["type" .= ("string" :: Text), "enum" .= (["any", "new", "used"] :: [Text])]
          , "min_price" .= yenOrNull "下限（円）。無ければ null。"
          , "max_price" .= yenOrNull "上限（円）。無ければ null。"
          , "has" .= strings "出品の題に必ず含まれるべき語。0〜2個。"
          , "lacks" .= strings "出品の題に含まれていたら外す語。0〜3個。"
          ]
    , "required" .= (["terms", "market", "min_price", "max_price", "has", "lacks"] :: [Text])
    , "additionalProperties" .= False
    ]
 where
  strings :: Text -> Value
  strings d = object ["type" .= ("array" :: Text), "items" .= object ["type" .= ("string" :: Text)], "description" .= d]
  yenOrNull :: Text -> Value
  yenOrNull d = object ["type" .= (["integer", "null"] :: [Text]), "description" .= d]
