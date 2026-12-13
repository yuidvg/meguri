-- | KOMEHYO。一覧は ul.result-list の中の li のカード（a.p-link--card）を読む。
--
-- カードは、商品名・ブランド・「ランク：中古品A」・「在庫店舗：◯◯」・「￥500,000(税込)」を持つ。値下げ前の額（取り消し線）は読まない。
-- 0件のページは、空の ul.result-list と「商品が見つかりません。」。
module Meguri.Site.Komehyo (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parseYen, taxMark)
import Meguri.Site.Common
import Meguri.Text (squish)
import Meguri.Types
import Protolude

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = mapMaybe one (subtrees (hasClass "p-link--card") region)
    , zero = "商品が見つかりません" `T.isInfixOf` html
    , follow = []
    }
 where
  region = concat (take 1 (subtrees (hasClass "result-list") ts))
  one el = do
    href <- attr "href" =<< head el
    let url = stripQuery (absUrl ctx.pageUrl href)
        part c = textOfClass c el
        -- 「ランク：中古品A」「在庫店舗：名古屋本館」の、コロンの後ろ
        value c = mfilter (not . T.null) (T.strip . T.drop 1 . T.dropWhile (/= '：') <$> part c)
        priceText = squish . innerText <$> head (concatMap (subtrees (hasClass "p-link__txt--price")) (subtrees (hasClass "p-link__end") el))
        store = value "p-link__txt--store"
    pure
      (listOffer ctx url)
        { name = slMaybe "商品名が読めなかった" (part "p-link__txt--productsname")
        , priceIncl = case priceText of
            Just t
              | taxMark t /= Just MarkIncl -> (missing SearchList "価格の欄に「税込」の表示が無い") {raw = Just t}
              | Just y <- parseYen t -> (sl y) {raw = Just t}
            _ -> missing SearchList "価格が読めなかった"
        , stock = case store of
            Just s -> gotRaw SearchList ("在庫店舗：" <> s) InStock
            Nothing -> missing SearchList "一覧に在庫店舗の表示なし"
        , seller = withNote "直販（販売者は店そのもの）" (sl "KOMEHYO")
        , image = slMaybe "画像なし" (attr "src" =<< find (isJust . attr "src") el)
        , condition = slMaybe "ランクの表示なし" (value "p-link__txt--rank")
        , keys = noKeys {siteItemId = head (filter (not . T.null) (drop 1 (T.splitOn "/product/" url) >>= T.splitOn "/"))}
        }
