-- | ASKUL。一覧は、検索結果の入れ物（#itemRefineSearch-searchResultBody）の中の m-itemcard のカードを読む。
--
-- カードの価格は「￥1,234（税込）」。バリエーションのあるカードは「￥398~（税込）」で、いちばん安いものの額なので、価格としては読まない。
-- 在庫は、買えないときの「現在ご注文いただけません」だけが出る。
-- 0件のページは「検索結果は0件でした。」で、その下に並ぶのは別の商品なので読まない。
module Meguri.Site.Askul (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parseYen, taxMark)
import Meguri.Site.Common
import Meguri.Site.Store (visibleText)
import Meguri.Text (squish)
import Meguri.Types
import Protolude

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = if zero then [] else mapMaybe one (subtrees (hasClass "m-itemcard") region)
    , zero = zero
    , follow = []
    }
 where
  zero = "検索結果は0件でした" `T.isInfixOf` html
  region = concat (take 1 (subtrees (\t -> attr "id" t == Just "itemRefineSearch-searchResultBody") ts))
  one el = do
    link <- find (hasClass "m-itemcard_link") el
    href <- attr "href" link
    let url = stripQuery (absUrl ctx.pageUrl href)
        name = mfilter (not . T.null) (squish <$> attr "title" link) <|> textOfClass "m-itemcard_name" el
        priceText = textOfClass "a-price_value" el
        incl = (taxMark =<< textOfClass "a-price_after" el) == Just MarkIncl
        ranged = maybe False (\t -> any (`T.isInfixOf` t) ["~", "～", "〜"]) priceText
        closed = "現在ご注文いただけません"
        img = find (hasClass "a-img_img") el
    pure
      (listOffer ctx url)
        { name = slMaybe "商品名が読めなかった" name
        , priceIncl = case (parseYen =<< priceText, incl, ranged) of
            (Just _, _, True) -> (missing SearchList "バリエーションのカードで、額は「いちばん安いものの額~」。どの品の額かは一覧では決まらない") {raw = priceText}
            (Just y, True, False) -> (sl y) {raw = priceText}
            (Just _, False, False) -> (missing SearchList "価格の欄に「税込」の表示が無い") {raw = priceText}
            _ -> missing SearchList "価格が読めなかった"
        , stock =
            if closed `T.isInfixOf` visibleText el
              then gotRaw SearchList closed OutOfStock
              else missing SearchList "一覧に在庫の表示なし"
        , seller = withNote "直販（販売者は店そのもの）" (sl "ASKUL")
        , image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> ((attr "data-src" =<< img) <|> (attr "src" =<< img)))
        , keys = noKeys {siteItemId = attr "data-catalog-item-code" =<< find (hasClass "m-itemcard_body") el}
        }
