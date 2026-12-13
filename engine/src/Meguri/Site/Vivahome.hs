-- | ビバホーム（ビバムサシオンライン）。一覧は div.product[data-pid] のタイルを読む。data-pid は JAN。
--
-- タイルの額は「129円（税込）」（span.value の content）。色やサイズで額が違うタイルは「1,980～2,980円（税込）」で、どの品の額かは決まらないので、価格としては読まない。
-- 「店舗でのみ取り扱い商品」の札が付いたものは、通販では買えない。
-- 0件のページは「ご指定の条件に一致する商品が見つかりませんでした。」。検索は緩く、でたらめな語にも似た綴りの商品を返すことがある。
module Meguri.Site.Vivahome (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parseYen, taxMark)
import Meguri.Site.Common
import Meguri.Site.Store (validEan13)
import Meguri.Text (squish)
import Meguri.Types
import Protolude

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = mapMaybe one (subtrees (\t -> hasClass "product" t && isJust (attr "data-pid" t)) ts)
    , zero = "条件に一致する商品が見つかりませんでした" `T.isInfixOf` html
    , follow = []
    }
 where
  one el = do
    nameEl <- head (subtrees (hasClass "pdp-link") el)
    href <- attr "href" =<< find (isJust . attr "href") nameEl
    let url = stripQuery (absUrl ctx.pageUrl href)
        pid = attr "data-pid" =<< head el
        priceText = squish . innerText <$> head (subtrees (hasClass "price") el)
        ranged = maybe False (\t -> any (`T.isInfixOf` t) ["～", "~", "〜"]) priceText
        storeOnly = textOfClass "arclands-onlyStore" el
    pure
      (listOffer ctx url)
        { name = slMaybe "商品名が読めなかった" (mfilter (not . T.null) (Just (squish (innerText nameEl))))
        , priceIncl = case priceText of
            Nothing -> missing SearchList "価格が読めなかった"
            Just t
              | ranged -> (missing SearchList "色やサイズで額が違うタイルで、額は幅で出る。どの品の額かは一覧では決まらない") {raw = Just t}
              | taxMark t /= Just MarkIncl -> (missing SearchList "価格の欄に「税込」の表示が無い") {raw = Just t}
              | Just y <- parseYen t -> (sl y) {raw = Just t}
              | otherwise -> (missing SearchList "価格が読めなかった") {raw = Just t}
        , stock = case storeOnly of
            Just s -> withNote "通販では買えない" (gotRaw SearchList s OutOfStock)
            Nothing -> missing SearchList "一覧に在庫の表示なし"
        , seller = withNote "直販（販売者は店そのもの）" (sl "ビバホーム")
        , image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> (attr "src" =<< find (hasClass "tile-image") el))
        , keys = noKeys {jan = mfilter validEan13 pid, siteItemId = pid}
        }
