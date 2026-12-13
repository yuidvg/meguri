-- | モバオク。一覧は li.item-box のカード（ページは Shift_JIS）。
--
-- カードの額は現在価格（itemprop="lowPrice"）。その右に、入札の数と残りの時間（「6日」「3時間」）が出る。終わる時刻は一覧に無い。
-- 印（マークの意味は https://www.mbok.jp/liguide/1-1.html#mark_desc）：unused_icon＝新品または未使用品、
-- icon_dce＝即決価格あり（額は一覧に無い）、shipfree_icon＝送料無料。
-- 0件のページは「…を含むアイテムは見つかりませんでした。」。
module Meguri.Site.Mbok (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (parseYen)
import Meguri.Site.Common
import Meguri.Text (squish)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag (..))

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = mapMaybe one (subtrees (hasClass "item-box") ts)
    , zero = "アイテムは見つかりませんでした" `T.isInfixOf` html
    , follow = []
    }
 where
  one el = do
    href <- attr "href" =<< find (hasClass "item-thumb") el
    let url = stripQuery (absUrl ctx.pageUrl href)
        has c = any (hasClass c) el
        prop p = find (\t -> attr "itemprop" t == Just p) el
        priceText = firstTextWhere (\t -> attr "itemprop" t == Just "lowPrice") el
        -- 額の段落のあとに、入札の数の段落と、残りの時間の段落が並ぶ
        paras = map (squish . innerText) (subtrees (isEl "p") (concat (take 1 (subtrees (hasClass "item-main-info__head") el))))
        bidCount = readMaybe =<< head (drop 1 paras) :: Maybe Int
        left = mfilter (not . T.null) (head (drop 2 paras))
    pure
      (listOffer ctx url)
        { name = slMaybe "商品名が読めなかった" (firstTextWhere (\t -> attr "itemprop" t == Just "name") el)
        , priceIncl =
            (if has "icon_dce" then withNote "現在価格。即決価格あり（額は一覧に無い）" else withNote "現在価格。落札できた場合の額")
              (slMaybe "価格が読めなかった" (parseYen =<< priceText))
        , shipping = if has "shipfree_icon" then gotRaw SearchList "送料無料の印" Free else missing SearchList "一覧に送料の表示なし（送料無料の印が無い）"
        , stock = case bidCount of
            Just n -> maybe identity (\l -> withNote ("残り " <> l <> "（終わる時刻は一覧に無い）")) left (sl (Auction {bids = n, endsAt = ""}))
            Nothing -> missing SearchList "入札の数が読めなかった"
        , seller = slMaybe "出品者名なし" (textOfClass "owner-name" el >>= head . T.splitOn "（" >>= mfilter (not . T.null) . Just . T.strip)
        , image = slMaybe "画像なし" (attr "src" =<< prop "image")
        , condition = if has "unused_icon" then gotRaw SearchList "新品・未使用の印" "新品または未使用品" else missing SearchList "状態の表示なし（新品・未使用の印が無い）"
        , keys = noKeys {siteItemId = attr "data-item-id" =<< head el}
        }

isEl :: Text -> Tag Text -> Bool
isEl n t = (fst <$> tagOpenParts t) == Just n
