-- | ノジマオンライン。一覧は shouhinlist のカードだけ（0件のページにはおすすめの商品が並ぶが、
-- カードでないので拾わない）。0件のときは HTTP 404 が返る。
--
-- 個別ページは、本文の pricenew が税込価格。JSON-LD の offers（BackOrder・ JAN）もある。
module Meguri.Site.Nojima (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (TaxMark (..), parsePrice, parseYen)
import Meguri.Site.Common
import Meguri.Site.Store (cartWhere, validEan13, visibleText)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..))

adapter :: Adapter
adapter = Adapter (Just listPage) (Just itemPage)

-- | ときどき 403 を出す販路なので、0件の判断は 404 と本文の「全0件」でだけ（403 はここに来ない）
listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts _ =
  let offers = mapMaybe one (subtrees (hasClass "shouhinlist") ts)
   in ListOut {offers, zero = ctx.httpStatus == 404 || "全0件" `T.isInfixOf` visibleText ts, follow = []}
 where
  one el = do
    href <- attr "href" =<< find (maybe False ("/commodity/" `T.isInfixOf`) . attr "href") el
    let name = textOfClass "textOverflowShohinmei" el
        priceText = textOfClass "price" el
        code = T.takeWhileEnd (/= '/') (T.dropWhileEnd (== '/') href)
     in pure
          (listOffer ctx (absUrl ctx.pageUrl href))
            { name = slMaybe "商品名が読めなかった" name
            , priceIncl = case parseYen =<< priceText of
                Just y -> withNote "一覧の価格（税込の表示）" ((sl y) {raw = priceText})
                Nothing -> missing SearchList "価格が読めなかった"
            , seller = slMaybe "一覧に販売者の表示なし" (Just "ノジマオンライン")
            , image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> (attr "src" =<< find (\t -> isImg t && hasClass "main" t) el))
            , keys = noKeys {jan = mfilter validEan13 (Just code), siteItemId = Just code}
            }
  isImg = \case
    TagOpen "img" _ -> True
    _ -> False

-- | 個別ページ。本文の pricenew が主の商品の税込価格（span.price は関連商品の価格にも入るので、
-- 位置で区別する）。送料は修理時往復送料の表示はあるが、配送の送料ではないので読まない。
itemPage :: ItemCtx -> Draft -> Draft
itemPage ctx d =
  d
    { priceIncl = case parsePrice =<< textOfClass "pricenew" ctx.tags of
        Just (y, Just MarkIncl) -> gotRaw Body (fromMaybe "" (textOfClass "pricenew" ctx.tags)) y
        _ -> missing Body "本文の税込価格（pricenew）が読めなかった"
    , buy = case cartWhere "カートに入れる" (\t -> attr "alt" t == Just "カートに入れる") ctx.tags of
        Just b -> got Body b
        Nothing -> missing Body "カートのボタンが見つからない"
    , seller = d.seller `orField` withNote "直販（販売者は店そのもの）" (got Body "ノジマオンライン")
    , shipping = missing Body "個別ページに送料の表示なし（修理時往復送料の表示は修理の見積もりで、配送の送料ではない）"
    , keys = d.keys {jan = d.keys.jan <|> mfilter validEan13 d.keys.siteItemId}
    }