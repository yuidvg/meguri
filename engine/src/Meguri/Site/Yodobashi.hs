-- | ヨドバシ.com。一覧は srcResultItem_block のカード（data-sku が商品番号）。
-- 0件のページは「"◯◯"の検索に一致する商品は見つかりませんでした」（そのページにも、おすすめの商品の枠が出る。読まない）。
--
-- 価格は productPrice の「￥40,800」で、一覧に「税込」の文字は無い。ヨドバシ.com の表示価格は税込
-- （2026-12-13 に、個別ページの「（税込）」の表示と同じ額であることを確かめたサイトの決まり）。
-- 「店頭でのみ販売しています」のカードには価格が無い（通販では買えない）。
module Meguri.Site.Yodobashi (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (parseYen)
import Meguri.Site.Common
import Meguri.Site.Store (stockFromWords)
import Meguri.Text (squish)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..), innerText)

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = if zero then [] else mapMaybe one (subtrees (hasClass "srcResultItem_block") ts)
    , zero
    , follow = []
    }
 where
  zero = "の検索に一致する商品は見つかりませんでした" `T.isInfixOf` html
  one el = do
    href <- find ("/product/" `T.isPrefixOf`) (mapMaybe (attr "href") el)
    let priceText = textOfClass "productPrice" el
        -- pName は、メーカー名と商品名の2つの段落
        nameText = case [squish x | TagText x <- concat (take 1 (subtrees (hasClass "pName") el)), not (T.null (T.strip x))] of
          [] -> Nothing
          ps -> Just (T.unwords ps)
        storeOnly = "店頭でのみ販売" `T.isInfixOf` innerText el
        -- 在庫の言い回しは、緑か赤の文字（「在庫あり」「在庫残少 ご注文はお早めに！」「お取り寄せ」）。赤にはお届け日も入る
        marks = [squish (innerText s) | s <- subtrees (\t -> hasClass "green" t || hasClass "red" t) el]
        stockOf s
          | "販売を終了" `T.isInfixOf` s = Just OutOfStock
          | otherwise = stockFromWords s
        pointText = (\s -> T.takeWhile (\c -> isDigit c || c == ',') (T.strip s)) <$> head [x | TagText x <- concat (take 1 (subtrees (hasClass "goldPoint") el))]
    pure
      (listOffer ctx (absUrl ctx.pageUrl href))
        { name = slMaybe "商品名が読めなかった" nameText
        , priceIncl = case parseYen =<< priceText of
            Just y -> withNote "一覧に「税込」の表示は無い。ヨドバシ.com の表示価格は税込（2026-12-13 に確かめたサイトの決まり）" ((sl y) {raw = priceText})
            Nothing
              | storeOnly -> missing SearchList "一覧に価格なし（店頭でのみ販売）"
              | otherwise -> missing SearchList "価格が読めなかった"
        , stock = case (storeOnly, find (isJust . stockOf) marks) of
            (True, _) -> withNote "店頭でのみ販売（通販では買えない）" (gotRaw SearchList "店頭でのみ販売しています" OutOfStock)
            (_, Just s) | Just v <- stockOf s -> gotRaw SearchList s v
            _ -> case head (filter (not . T.null) marks) of
              Just s -> (missing SearchList "在庫の表示を解釈できなかった") {raw = Just s}
              Nothing -> missing SearchList "一覧に在庫の表示なし"
        , seller = withNote "直販（販売者は店そのもの）" (sl "ヨドバシ.com")
        , image = slMaybe "画像なし" (attr "src" =<< find (isJust . attr "src") el)
        , points = withNote (pointsNote ctx.signedIn) (slMaybe "ポイントの表示なし" (readMaybe . T.filter isDigit =<< mfilter (T.any isDigit) pointText))
        , keys = noKeys {siteItemId = attr "data-sku" =<< head el}
        }
