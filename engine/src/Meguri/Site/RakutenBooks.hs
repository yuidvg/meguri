-- | 楽天ブックス。一覧は rbcomp__item-list__item のカード。紙の本・CD などは /rb/{番号}/、電子書籍（楽天Kobo）は /rk/{番号}/。
-- 0件のページは「「楽天ブックス」内には商品が見つかりませんでした」。この文のあとに「代わりに「◯◯」に関連する検索結果を
-- 表示しています」と、語を含まない商品のカードが並ぶことがある（「WH-1000XM5」で、洋書の電子書籍が369件）。それは読まない。
--
-- 価格は「408 円 (税込)」。隣の「旧定価」（rbcomp__line-through）は読まない。無料の電子書籍は「無料」とだけ出る。
module Meguri.Site.RakutenBooks (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parseYen, taxMark)
import Meguri.Site.Common
import Meguri.Site.Store (stockFromWords, validEan13)
import Meguri.Text (squish)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..))

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = if zero then [] else mapMaybe one (subtrees (hasClass "rbcomp__item-list__item") ts)
    , zero
    , follow = []
    }
 where
  zero = "内には商品が見つかりませんでした" `T.isInfixOf` html
  one el = do
    href <- stripQuery <$> (attr "href" =<< find (isJust . attr "href") el)
    let url = absUrl ctx.pageUrl href
        priceText = textOfClass "rbcomp__item-list__item__price" el
        incl = (taxMark =<< textOfClass "rbcomp__item-list__item__tax" el) == Just MarkIncl
        stockText = textOfClass "rbcomp__item-list__item__stock" el
        texts = [squish x | TagText x <- el]
        mark = find (isJust . attr "data-isbn-jan") el
        paper = "/rb/" `T.isInfixOf` url
    pure
      (listOffer ctx url)
        { name = slMaybe "商品名が読めなかった" (textOfClass "rbcomp__item-list__item__title" el)
        , priceIncl = case (priceText, parseYen =<< priceText, incl) of
            (Just "無料", _, _) -> gotRaw SearchList "無料" (Yen 0)
            (_, Just y, True) -> (sl y) {raw = priceText}
            (_, Just _, False) -> (missing SearchList "価格の欄に「税込」の表示が無い") {raw = priceText}
            _ -> missing SearchList "価格が読めなかった"
        , shipping =
            if "送料無料" `elem` texts
              then gotRaw SearchList "送料無料" Free
              else missing SearchList "一覧に送料の表示なし（個別ページで確かめる）"
        , stock = case stockText of
            Just s
              | "ご注文できない" `T.isInfixOf` s -> gotRaw SearchList s OutOfStock
              | Just v <- stockFromWords s -> gotRaw SearchList s v
              | otherwise -> (missing SearchList "在庫の表示を解釈できなかった") {raw = Just s}
            Nothing -> missing SearchList "一覧に在庫の表示なし"
        , seller =
            if paper
              then withNote "直販（販売者は店そのもの）" (sl "楽天ブックス")
              else missing SearchList "一覧に販売者の表示なし（電子書籍）"
        , image = slMaybe "画像なし" (stripQuery <$> (attr "src" =<< find (isJust . attr "src") el))
        , keys =
            noKeys
              { jan = mfilter validEan13 (attr "data-isbn-jan" =<< mark)
              , siteItemId = attr "data-item-id" =<< mark
              }
        }
