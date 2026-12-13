-- | item：個別ページを読み、基準の項目を出どころつきで出す
module Meguri.Item
  ( extractItem
  , extractItemAs
  , readItem
  , readItemShipped
  , ItemResult (..)
  ) where

import Meguri.Catalog (Channel (..))
import Meguri.Confirm (toReading)
import Meguri.Extract.Generic (genericDraft)
import Data.Time (UTCTime)
import Meguri.Extract.Html (parse)
import Meguri.Fetch.Http
import Meguri.Sanitize (tidyOffer)
import Meguri.Ship (Pref, ShipPlan (..), applyShipping, shipPlan)
import Meguri.Site.Common
import Meguri.Sites
import Meguri.Types
import Protolude

-- | HTMLの文字列 → 記録（純粋）。HTTP で取ったページにも fixture にも、同じ関数を使う。
extractItem :: Text -> Text -> Text -> Reading
extractItem = extractItemAs False

-- | 1番目は、Cookie を付けて取ったページか（ポイントの注記が変わる）
extractItemAs :: Bool -> Text -> Text -> Text -> Reading
extractItemAs signedIn url stamp html =
  let ts = parse html
      def = siteForUrl url
      -- カタログに無いサイト（価格.com から行く店など）は、ホスト名で呼ぶ
      siteId = maybe (hostOf url) (.sid) def
      base = genericDraft siteId url stamp ts
   in case def >>= (.itemX) . adapterFor of
        Just f -> toReading True (tidyOffer (f (ItemCtx url ts html signedIn) base))
        Nothing -> toReading False (tidyOffer base)

-- | 個別ページを読みに行った結果
data ItemResult
  = -- | 取りに行ったが、読めなかった。その取得
    ItemUnread [Attempt]
  | -- | 読めた。取得は、個別ページと、送料を問い合わせたならその問い合わせ
    ItemRead Reading [Attempt]

-- | 個別ページを取りに行って読む
readItem :: Fetcher -> Maybe UTCTime -> Text -> IO ItemResult
readItem f deadline url = do
  -- カタログの段によらず、取りに行く（段は見込み。読めなければ、その取得の結果が残る）
  (a, loaded) <- attempt f deadline DetailPage (maybe (page url) (\c -> pageFor (bestEffort c) url) (siteForUrl url))
  pure $ case (a.outcome, loaded) of
    (Got, Just p) -> ItemRead (extractItemAs (signedIn f url) url p.at p.text) [a]
    _ -> ItemUnread [a]

-- | 'readItem' に加えて、配送先（MEGURI_PREF）が決まっていて、送料を計算できるサイトなら、
-- 送料を問い合わせて記録に入れる。
--
-- 問い合わせを取れなければ、記録の送料はページの値のままで、問い合わせの取得がその結果を持つ。
-- 応答は取れたが送料を読めなければ、送料の項目の注記に、そう書く。
readItemShipped :: Fetcher -> Maybe UTCTime -> Maybe Pref -> Text -> IO ItemResult
readItemShipped f deadline pref url = do
  r <- readItem f deadline url
  case (r, pref >>= (`shipPlan` url)) of
    (ItemRead rec as, Just plan) -> do
      (a, loaded) <- attempt f deadline ShipQuery plan.req
      pure $ case loaded >>= \p -> plan.readFee p.text of
        Just fee -> ItemRead (applyShipping fee rec) (as <> [a])
        Nothing | isJust loaded -> ItemRead (unreadFee rec) (as <> [a])
        Nothing -> ItemRead rec (as <> [a])
    _ -> pure r
 where
  unreadFee rec =
    let o = rec.offer {shipping = withNote "送料の問い合わせの応答から、送料を読めなかった" rec.offer.shipping}
     in Reading {offer = o, adapter = rec.adapter, confirmation = rec.confirmation}
