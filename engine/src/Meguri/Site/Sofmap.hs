-- | ソフマップの検索の一覧。
--
-- 検索のページ（search_result.aspx）は枠だけで、一覧は product_list_parts.aspx（同じ引数）を後から読み込む作り。
-- なので、枠のページからは一覧のURLへ進み、一覧のページでカード（ul#change_style_list の li）を読む。
--
-- カードは、ブランド・商品名・「¥40,800(税込)」・在庫の札（在庫あり・数量限定・在庫限り・店舗併売品）を持つ。
-- 中古の一覧には、同じ製品の中古をまとめたカード（「中古商品が計38点あります」「¥15,980(税込)～」）が並ぶ。
-- まとめのカードは売り物ではないので読まず、その先（new_jan=… の一覧。1点ごとのカードが並ぶ）へ進む。進むのは安い順に3つまで。
-- 0件の一覧は「該当商品がありませんでした。」。
module Meguri.Site.Sofmap (listPage) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parseYen, taxMark)
import Meguri.Site.Common
import Meguri.Site.Store (stockFromWords)
import Meguri.Text (queryParam, squish)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..))

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html
  | "/search_result.aspx" `T.isInfixOf` ctx.pageUrl = ListOut [] False [partsUrl ctx.pageUrl]
  | otherwise =
      ListOut
        { offers = [o | Right o <- cards]
        , zero = "該当商品がありませんでした" `T.isInfixOf` html
        , follow = take 3 [u | Left u <- cards]
        }
 where
  cards = mapMaybe one (subtrees (isEl "li") (concat (take 1 (subtrees (\t -> attr "id" t == Just "change_style_list") ts))))
  one el = do
    nameEl <- head (subtrees (hasClass "product_name") el)
    href <- attr "href" =<< head nameEl
    let url = absUrl ctx.pageUrl href
        part c = textOfClass c el
        priceText = part "price"
        stockText = squish . innerText <$> head (subtrees (\t -> hasClass "ic" t && hasClass "stock" t) el)
        used = any (\t -> hasClass "item-type" t && hasClass "used" t) el
        rank = T.takeWhile (/= '.') . T.takeWhileEnd (/= '_') <$> (attr "src" =<< find (hasClass "usedrank") el)
        store = squish . innerText <$> head (concatMap (subtrees (isEl "dd")) (subtrees (hasClass "used_link") el))
    if "/search_result.aspx" `T.isInfixOf` url
      then pure (Left (partsUrl url))
      else
        pure . Right $
          (listOffer ctx url)
            { name = slMaybe "商品名が読めなかった" (T.unwords <$> nonEmpty' (catMaybes [part "brand", mfilter (not . T.null) (Just (squish (innerText nameEl)))]))
            , priceIncl = case priceText of
                Just t
                  | taxMark t /= Just MarkIncl -> (missing SearchList "価格の欄に「税込」の表示が無い") {raw = Just t}
                  | Just y <- parseYen t -> (sl y) {raw = Just t}
                _ -> missing SearchList "価格が読めなかった"
            , stock = case stockText of
                Just s
                  | Just v <- stockFromWords s -> gotRaw SearchList s v
                  -- 数量限定・在庫限り・店舗併売品（店頭でも売っている在庫）は、在庫がある札
                  | s `elem` ["数量限定", "在庫限り", "店舗併売品"] -> maybe identity (\w -> withNote ("取扱店舗：" <> w)) (mfilter (const used) store) (gotRaw SearchList s InStock)
                  | otherwise -> (missing SearchList "在庫の表示を解釈できなかった") {raw = Just s}
                Nothing -> missing SearchList "一覧に在庫の表示なし"
            , seller = withNote "直販（販売者は店そのもの）" (sl "ソフマップ")
            , image = slMaybe "画像なし" (head [absUrl ctx.pageUrl s | t <- el, Just s <- [attr "src" t], "image.sofmap.com" `T.isInfixOf` s])
            , condition = if used then slMaybe "ランクの表示なし" (("中古ランク" <>) <$> mfilter (not . T.null) rank) else missing SearchList "状態の表示なし"
            , keys = noKeys {siteItemId = queryParam "sku" url}
            }
  nonEmpty' xs = if null xs then Nothing else Just xs

-- | 検索のページ（か、まとめのカードの先）のURLを、同じ引数の一覧のURLにする
partsUrl :: Text -> Text
partsUrl = T.replace "/search_result.aspx" "/product_list_parts.aspx"

isEl :: Text -> Tag Text -> Bool
isEl n t = (fst <$> tagOpenParts t) == Just n
