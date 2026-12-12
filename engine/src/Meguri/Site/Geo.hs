-- | ゲオオンラインストア（中古）。検索語は Shift_JIS。
--
-- 一覧は ul.itemList の li のカード（a.sendDatalayer のリンク）。0件のページは ul.itemList が
-- 無くて、「～の検索結果」の表示だけが残る。
-- 個別ページは Akamai の bm-verify の待ちページで、HTTP では読めない（分類が「停止」になる）。
-- なので個別ページの値は読まず、一覧の値だけを返す。
module Meguri.Site.Geo (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (parseYen)
import Meguri.Site.Common
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..))

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  let region = listToMaybe (subtrees (\t -> hasClass "itemList" t) ts)
      offers = maybe [] (mapMaybe one . subtrees (\t -> hasClass "sendDatalayer" t)) region
   in ListOut {offers, zero = null offers && textHas ["の検索結果"] html, follow = []}
 where
  one el = do
    href <- attr "href" =<< find (maybe False ("/shop/g/" `T.isInfixOf`) . attr "href") el
    let name = textOfClass "itemName" el
        priceText = textOfClass "sellPtnLeftPrice" el
     in pure
          (listOffer ctx href)
            { name = slMaybe "商品名が読めなかった" name
            , priceIncl = case parseYen =<< priceText of
                Just y -> withNote "一覧の価格（サイトの価格は税込。2026-11-21 に個別ページで確かめた）" ((sl y) {raw = priceText})
                Nothing -> missing SearchList "価格が読めなかった"
            , seller = slMaybe "一覧に販売者の表示なし" (Just "ゲオ")
            , image = slMaybe "画像なし" (attr "src" =<< find (\t -> isImg t && maybe False ("eccdn.geo-online" `T.isInfixOf`) (attr "src" t)) el)
            , condition = slMaybe "状態の表示なし" (textOfClass "labelSituation" el)
            , keys = noKeys {siteItemId = Just (T.takeWhileEnd isDigit (T.dropWhileEnd (== '/') href))}
            }
  isImg = \case
    TagOpen "img" _ -> True
    _ -> False