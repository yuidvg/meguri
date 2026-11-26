-- | モノタロウ。一覧は li の data-ee-* の属性のカード。個別ページは品番の一覧ページで、
-- 最初の行（data-e2e="item_info"）の品番を読む。
--
-- クラス名（_2lQz1a_… など）はビルドごとに変わる。位置に頼るものは属性（data-ee-*・data-mtc・
-- data-e2e）で、金額の欄はクラス名の後半（TaxIncluded・TaxExcluded・Price--Normal）で照らす。
module Meguri.Site.Monotaro (adapter) where

import Data.Text qualified as T
import Meguri.Catalog (Channel (..), lookupSite)
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parsePrice, parseYen)
import Meguri.Site.Common
import Meguri.Site.Store (buttonWith)
import Meguri.Sites.Match (matchesItem)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..))

adapter :: Adapter
adapter = Adapter (Just listPage) (Just itemPage)

def :: Maybe Channel
def = lookupSite "monotaro"

-- | 一覧のカード。li の data-ee-position と data-ee-product-code の両方のあるものだけ
listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  let offers = mapMaybe one (subtrees (\t -> isJust (attr "data-ee-position" t) && isJust (attr "data-ee-product-code" t)) ts)
   in ListOut {offers, zero = null offers && textHas ["一致する商品はありません"] html, follow = []}
 where
  one el = do
    d <- def
    href <- attr "href" =<< find (maybe False (matchesItem d . absUrl ctx.pageUrl) . attr "href") el
    let name = firstTextWhere (\t -> attr "data-mtc" t == Just "scn,name") el
        priceText = textOfClassPart "Price--Normal" el
        excl = attr "data-ee-price" =<< head el
     in pure
          (listOffer ctx (absUrl ctx.pageUrl href))
            { name = slMaybe "商品名が読めなかった" name
            , priceIncl = case parsePrice =<< priceText of
                Just (y, Just MarkIncl) -> withNote "一覧の価格は品番ごとの最小額（「～」の表示）" (gotRaw SearchList (fromMaybe "" priceText) y)
                _ -> missing SearchList "価格が読めなかった"
            , priceExcl = case excl of
                Just dp | Just y <- parseYen dp -> withNote "一覧の data-ee-price（税別の最小額）" ((sl y) {raw = Just dp})
                _ -> missing SearchList "税別の額が読めなかった"
            , seller = slMaybe "一覧に販売者の表示なし" (Just "モノタロウ")
            , image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> (attr "src" =<< find (\t -> isImg t && maybe False ("images-monotaro" `T.isInfixOf`) (attr "src" t)) el))
            , stock = missing SearchList "一覧に在庫の表示なし"
            , keys = noKeys {siteItemId = attr "data-ee-product-code" =<< head el}
            }
  isImg = \case
    TagOpen "img" _ -> True
    _ -> False

-- | 個別ページ（/g/{番号}/）は品番の一覧ページ。最初の行（data-e2e="item_info"）の品番を読む。
-- 税込は（税込）の表示のある欄、税別は TaxExcluded の欄（data-ee-price と同じ額）。
itemPage :: ItemCtx -> Draft -> Draft
itemPage ctx d = case subtrees (\t -> attr "data-e2e" t == Just "item_info") ctx.tags of
  [] ->
    d
      { priceIncl = missing Body "品番の行（data-e2e=item_info）が無い"
      , priceExcl = missing Body "品番の行（data-e2e=item_info）が無い"
      }
  (row : _) ->
    let incl = textOfClassPart "TaxIncluded" row
        excl = textOfClassPart "TaxExcluded" row
        -- 品番行の2番目の欄（リンクの品番の次）は型番
        model = case drop 1 (subtrees (hasClassPart "OrderData") row) of
          (td : _) -> Just (squish (innerText td))
          _ -> Nothing
        rowCode = attr "data-ee-monotaro-no" =<< head row
     in d
          { priceIncl = case parsePrice =<< incl of
              Just (y, Just MarkIncl) -> gotRaw Body (fromMaybe "" incl) y
              _ -> missing Body "品番の行の税込価格（（税込）の付いた額）が読めなかった"
          , priceExcl = case parseYen =<< excl of
              Just y -> withNote "品番の行の税別の欄" (gotRaw Body (fromMaybe "" excl) y)
              Nothing -> missing Body "品番の行の税別の欄が読めなかった"
          , buy = case buttonWith "バスケットに入れる" ctx.tags of
              Just b -> got Body b
              Nothing -> missing Body "「バスケットに入れる」のボタンが見つからない"
          , stock = missing Body "在庫の表示なし（出荷は「当日出荷」などの表示）"
          , seller = d.seller `orField` withNote "直販（販売者は店そのもの）" (got Body "モノタロウ")
          , shipping = missing Body "送料の表示なし"
          , keys = d.keys {model = model <|> d.keys.model, siteItemId = d.keys.siteItemId <|> rowCode}
          }
 where
  squish = T.unwords . T.words . T.map (\c -> if isSpace c then ' ' else c)