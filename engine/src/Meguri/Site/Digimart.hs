-- | デジマート（楽器などの、出品店ごとの中古市場）。
--
-- 一覧は itemSearchBlock（itemSearchListItem）のカード。出品店は itemShopInfo、状態は
-- state（「状態：B+」）、価格は「¥59,400 税込」の形（taxMark）。0件のページは
-- 「該当する商品が見つかりませんでした」。検索語は UTF-8。
module Meguri.Site.Digimart (adapter) where

import Data.Text qualified as T
import Meguri.Catalog (Channel (..), lookupSite)
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parsePrice)
import Meguri.Site.Common
import Meguri.Site.Store (cartWhere, compact)
import Meguri.Sites.Match (matchesItem)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..))

adapter :: Adapter
adapter = Adapter (Just listPage) (Just itemPage)

def :: Maybe Channel
def = lookupSite "digimart"

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  let offers = mapMaybe one (subtrees (\t -> hasClass "itemSearchBlock" t && hasClass "itemSearchListItem" t) ts)
   in ListOut {offers, zero = null offers && textHas ["該当する商品が見つかりません"] html, follow = []}
 where
  one el = do
    d <- def
    href <- attr "href" =<< find (maybe False (matchesItem d . absUrl ctx.pageUrl) . attr "href") el
    let name = textOfClass "ttl" el
        priceText = textOfClass "price" el
     in pure
          (listOffer ctx (absUrl ctx.pageUrl href))
            { name = slMaybe "商品名が読めなかった" name
            , priceIncl = case parsePrice =<< priceText of
                Just (y, Just MarkIncl) -> gotRaw SearchList (fromMaybe "" priceText) y
                _ -> missing SearchList "価格が読めなかった"
            , seller = slMaybe "一覧に出品店の表示なし" (textOfClass "itemShopInfo" el)
            , condition = slMaybe "状態の表示なし" (rankOf el)
            , image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> (attr "src" =<< find (\t -> isImg t && maybe False ("img.digimart" `T.isInfixOf`) (attr "src" t)) el))
            , keys = noKeys {siteItemId = attr "data-instrument-cd" =<< head el}
            }

isImg :: Tag Text -> Bool
isImg = \case
  TagOpen "img" _ -> True
  _ -> False

-- | 「状態：B+」→「状態 B+」（全角のコロンにも対応）
rankOf :: Tags -> Maybe Text
rankOf ts = do
  t <- textOfClass "state" ts
  let r = T.strip (T.drop 1 (T.dropWhile (\c -> c /= ':' && c /= '：') (compact t)))
  if T.null r then Nothing else Just ("状態 " <> r)

-- | 個別ページ。商品名は itemDetailIntro の h1。価格は price・taxMark「税込」。送料は
-- 「送料を確認する」の案内だけで、額はページに無い。
itemPage :: ItemCtx -> Draft -> Draft
itemPage ctx d =
  d
    { name = bodyField Body "商品名（itemDetailIntro の h1）が読めなかった" (h1Of ctx.tags) `orField` d.name
    , priceIncl = case prices of
        (raw, y) : _ -> gotRaw Body raw y
        [] -> missing Body "本文の税込価格（p.price・taxMark「税込」）が読めなかった"
    , seller = bodyField Body "出品店が読めなかった" (textOfClass "itemShopInfo" ctx.tags) `orField` d.seller
    , condition = bodyField Body "状態の表示なし" (rankOf ctx.tags) `orField` d.condition
    , buy = case cartWhere "カートに入れる" (hasClass "track-cart-add-button") ctx.tags of
        Just b -> got Body b
        Nothing -> missing Body "カートのボタンが見つからない"
    , shipping = gotRaw Body "送料を確認する" (ShipUnknown "送料を確認する")
    , keys = d.keys {siteItemId = d.keys.siteItemId <|> Just (T.takeWhileEnd (/= '/') (T.dropWhileEnd (== '/') (stripQuery ctx.pageUrl)))}
    }
 where
  -- 検索フォームの td.price は p でないので読まない。taxMark「税込」の付いた最初の p.price
  prices =
    [ (squish txt, y)
    | el <- subtrees (\t -> isP t && hasClass "price" t) ctx.tags
    , let txt = innerText el
    , Just (y, Just MarkIncl) <- [parsePrice txt]
    ]
  isP = \case
    TagOpen "p" _ -> True
    _ -> False
  squish = T.unwords . T.words . T.map (\c -> if isSpace c then ' ' else c)
  h1Of ts = firstTextWhere isH1 (fromMaybe [] (listToMaybe (subtrees (hasClass "itemDetailIntro") ts)))
  isH1 = \case
    TagOpen "h1" _ -> True
    _ -> False