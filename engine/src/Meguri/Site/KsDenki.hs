-- | ケーズデンキ。一覧は「商品検索結果」の入れ物（section.neoSwiperProd）の中の itemBlock のカードだけを読む。
-- 0件のページは「ご指定の条件に一致する商品情報が見つかりませんでした」。
--
-- カードの価格は「Web価格 2,200 円 (税込)」。商品番号（sku）は JAN。
module Meguri.Site.KsDenki (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parseYen, taxMark)
import Meguri.Site.Common
import Meguri.Site.Store (stockFromWords, validEan13)
import Meguri.Text (queryParam)
import Meguri.Types
import Protolude

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = mapMaybe one (subtrees (hasClass "itemBlock") region)
    , zero = "条件に一致する商品情報が見つかりませんでした" `T.isInfixOf` html
    , follow = []
    }
 where
  -- 検索結果の入れ物は、検索語を data-keyword に持つ
  region = concat (take 1 (subtrees (\t -> hasClass "neoSwiperProd" t && isJust (attr "data-keyword" t)) ts))
  one el = do
    href <- attr "href" =<< find (hasClass "itemBlockName") el
    let url = absUrl ctx.pageUrl href
        part c = textOfClass c el
        name = case catMaybes [part "itemMakerName", part "itemNameMain", part "itemModelNumName", part "itemColorName"] of
          [] -> Nothing
          ps -> Just (T.unwords ps)
        priceText = part "itemBlockIncPrice"
        incl = (taxMark =<< part "itemBlockIncInfo") == Just MarkIncl
        stockText = textOfClass "itemStockInfo" el
        sku = queryParam "sku" url
    pure
      (listOffer ctx url)
        { name = slMaybe "商品名が読めなかった" name
        , priceIncl = case (parseYen =<< priceText, incl) of
            (Just y, True) -> (sl y) {raw = priceText}
            (Just _, False) -> (missing SearchList "価格の欄に「税込」の表示が無い") {raw = priceText}
            _ -> missing SearchList "価格が読めなかった"
        , stock = case stockText of
            Just s | Just v <- stockFromWords s -> gotRaw SearchList s v
            Just s -> (missing SearchList "在庫の表示を解釈できなかった") {raw = Just s}
            Nothing -> missing SearchList "一覧に在庫の表示なし"
        , seller = withNote "直販（販売者は店そのもの）" (sl "ケーズデンキ")
        , image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> (attr "src" =<< find (isJust . attr "src") el))
        , keys = noKeys {jan = mfilter validEan13 sku, model = part "itemModelNumName", siteItemId = sku}
        }
