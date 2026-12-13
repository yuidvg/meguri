-- | 計画（'Plan'）を、engine の Request にする（純粋）。
--
-- 画面から来る値なので、先に確かめる（'checked'）。条件の名前は、画面に出す言い方にする。
module Meguri.Web.Plan
  ( literal
  , checked
  , toRequest
  , accept
  ) where

import Data.Text qualified as T
import Meguri.Query (Query (..), Seen)
import Meguri.Query qualified as Query
import Meguri.Render (yen)
import Meguri.Scope (Scope (..))
import Meguri.Search (Request (..), defaultEffort)
import Meguri.Selection (Criterion (..), Selection (..), everything)
import Meguri.Text (clean)
import Meguri.Types qualified as E
import Meguri.Web.Types
import Protolude

-- | 文を、そのまま検索語にする計画（解釈しない）
literal :: Text -> Plan
literal t = Plan {terms = [clean 80 t], market = AnyMarket, minPrice = Nothing, maxPrice = Nothing, has = [], lacks = [], smart = Nothing}

-- | 計画を確かめて、整える。受け付けない計画は、理由を返す
checked :: Plan -> Either Text Plan
checked p
  | null terms = Left "検索語が無い"
  | length terms > 3 = Left "検索語は3つまで"
  | length has > 5 || length lacks > 8 = Left "含む語・含まない語が多すぎる"
  | any (maybe False (< 0)) [p.minPrice, p.maxPrice] = Left "価格は0以上で書く"
  | otherwise = Right Plan {terms, market = p.market, minPrice = p.minPrice, maxPrice = p.maxPrice, has, lacks, smart}
 where
  tidy = ordNub . filter (not . T.null) . map (clean 80)
  terms = tidy p.terms
  has = tidy p.has
  lacks = tidy p.lacks
  smart = mfilter (not . T.null) (clean 300 <$> p.smart)

-- | 探している物と認める選び方。かける順は、価格の下限・上限・含む語・含まない語、最後にスマートフィルター（jev）
accept :: Plan -> Selection Seen
accept p =
  everything
    { criteria =
        [named ("価格が" <> yen (E.Yen n) <> "以上") (Query.minPrice n) | Just n <- [p.minPrice]]
          <> [named ("価格が" <> yen (E.Yen n) <> "以下") (Query.maxPrice n) | Just n <- [p.maxPrice]]
          <> [named ("名前に「" <> w <> "」を含む") (Query.nameHas w) | w <- p.has]
          <> [named ("名前に「" <> w <> "」を含まない") (Query.nameLacks w) | w <- p.lacks]
    , judges = [Query.smartFilter asked | Just asked <- [p.smart]]
    }
 where
  named :: Text -> Criterion Seen -> Criterion Seen
  named label c = Criterion {label, holds = c.holds}

-- | どこを：カタログの全部の販路。どこまで：engine の既定
toRequest :: Plan -> Request
toRequest p =
  Request
    { query = Query {terms = p.terms, accept = accept p}
    , scope = Scope {channels = everything, markets, pages = []}
    , effort = defaultEffort
    }
 where
  markets = case p.market of
    AnyMarket -> []
    NewOnly -> [E.New]
    UsedOnly -> [E.Used]
