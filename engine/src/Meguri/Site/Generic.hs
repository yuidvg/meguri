-- | サイトごとの読み方（アダプタ）が無い販路の、検索結果の読み取り。
--
-- 読むのは JSON-LD の ItemList と Product だけ。HTML の並びからは推し量らない。
-- 残すのは、題に検索語を全部含むものだけ（比べ方は @--has@ と同じ）。該当なしのページや検索結果の後ろに、
-- おすすめ・ランキングを JSON-LD で並べるサイトがある（ロコンドは、無い語でも120件を返す）。
-- 「該当なし」かどうかは分からないので、1件も残らなければ「読めず」になる（0件とは言わない）。
module Meguri.Site.Generic (listPage) where

import Data.List (nubBy)
import Data.Text qualified as T
import Meguri.Extract.Generic (cheapestOffer)
import Meguri.Extract.Html (Tags, absUrl)
import Meguri.Extract.JsonLd
import Meguri.Site.Common
import Meguri.Text (contains)
import Meguri.Types
import Protolude

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts _ = found (nubBy ((==) `on` (.url)) (mapMaybe one (concatMap products (ldValues ts))))
 where
  -- ItemList は、要素（ListItem の item か、要素そのもの）を開く
  products v
    | isType ["ItemList"] v = [fromMaybe el (at "item" el) | el <- maybe [] arr (at "itemListElement" v)]
    | otherwise = [v]
  one v = do
    p <- head (ldProducts [v])
    name <- p.name
    guard (all (`contains` name) (T.words ctx.term))
    let offer = cheapestOffer p
    href <- (str =<< at "url" v) <|> (offer >>= (.offerUrl))
    let url = absUrl ctx.pageUrl href
    -- 検索のページそのものを指す Product は、売り物ではない
    guard (stripQuery url /= stripQuery ctx.pageUrl)
    pure
      (listOffer ctx url)
        { name = sl name
        , priceIncl = case offer >>= (.currency) of
            -- 円でない価格（海外の販路）を、円の額として入れない
            Just cur | cur /= "JPY" -> slMaybe ("一覧の価格が円でない（" <> cur <> "）") Nothing
            _ -> withNote "税込かどうかは未確認（汎用の読み取り）" (slMaybe "一覧に価格なし" (Yen <$> (offer >>= (.price))))
        , image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> head p.images)
        , keys = noKeys {siteItemId = p.sku}
        }
