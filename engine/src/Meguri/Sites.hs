-- | アダプタの登録簿（カタログの adapter の id → アダプタ）と、URLからサイトを引く関数
module Meguri.Sites
  ( adapterFor
  , siteForUrl
  , bestEffort
  , matchesItem
  ) where

import Meguri.Catalog
import Meguri.Site.BookOff qualified as BookOff
import Meguri.Site.Common (Adapter (..), noAdapter)
import Meguri.Site.Digimart qualified as Digimart
import Meguri.Site.DirectStores qualified as DirectStores
import Meguri.Site.Geo qualified as Geo
import Meguri.Site.HardOff qualified as HardOff
import Meguri.Site.Monotaro qualified as Monotaro
import Meguri.Site.Nojima qualified as Nojima
import Meguri.Site.Shopify qualified as Shopify
import Meguri.Site.Jmty qualified as Jmty
import Meguri.Site.Kakaku qualified as Kakaku
import Meguri.Site.Askul qualified as Askul
import Meguri.Site.Komehyo qualified as Komehyo
import Meguri.Site.KsDenki qualified as KsDenki
import Meguri.Site.Mbok qualified as Mbok
import Meguri.Site.Sofmap qualified as Sofmap
import Meguri.Site.Tanomail qualified as Tanomail
import Meguri.Site.Vivahome qualified as Vivahome
import Meguri.Site.Malls qualified as Malls
import Meguri.Site.PayPayFleamarket qualified as PayPayFleamarket
import Meguri.Site.Rakuma qualified as Rakuma
import Meguri.Site.Rakuten qualified as Rakuten
import Meguri.Site.RakutenBooks qualified as RakutenBooks
import Meguri.Site.TreasureFactory qualified as TreasureFactory
import Meguri.Site.YahooShopping qualified as YahooShopping
import Meguri.Site.Yodobashi qualified as Yodobashi
import Meguri.Site.Yahuoku qualified as Yahuoku
import Protolude
import Meguri.Sites.Match (matchesItem)

adapterFor :: Channel -> Adapter
adapterFor s = case s.adapter of
  "rakuten" -> Rakuten.adapter
  "yahoo-shopping" -> YahooShopping.adapter
  "kakaku" -> Kakaku.adapter
  "yahuoku" -> Yahuoku.adapter
  "paypayfleamarket" -> PayPayFleamarket.adapter
  "rakuma" -> Rakuma.adapter
  "hardoff" -> HardOff.adapter
  "treasure-factory" -> TreasureFactory.adapter
  "jmty" -> Jmty.adapter
  "bookoff" -> BookOff.adapter
  "monotaro" -> Monotaro.adapter
  "nojima" -> Nojima.adapter
  "ksdenki" -> KsDenki.adapter
  "komehyo" -> Komehyo.adapter
  "mbok" -> Mbok.adapter
  "askul" -> Askul.adapter
  "tanomail" -> Tanomail.adapter
  "vivahome" -> Vivahome.adapter
  "yodobashi" -> Yodobashi.adapter
  "rakuten-books" -> RakutenBooks.adapter
  "geo" -> Geo.adapter
  "digimart" -> Digimart.adapter
  "loft" -> DirectStores.loft
  "francfranc" -> DirectStores.francfranc
  "unico" -> DirectStores.unico
  "kohnan" -> DirectStores.kohnan
  "dinos" -> DirectStores.dinos
  "japanet" -> DirectStores.japanet
  "iosys" -> DirectStores.iosys
  "cainz" -> DirectStores.cainz
  "costco" -> DirectStores.costco
  "ikea" -> DirectStores.ikea
  "sofmap" -> DirectStores.sofmap {listX = Just Sofmap.listPage}
  "hands" -> DirectStores.hands
  "ishibashi" -> DirectStores.ishibashi
  "lohaco" -> Malls.lohaco
  "aupay" -> Malls.aupay
  "buyma" -> Malls.buyma
  "locondo" -> Malls.locondo
  "cado" -> DirectStores.cado
  "okoku" -> DirectStores.okoku
  "wonderrex" -> Shopify.wonderrex
  "akachan" -> DirectStores.akachan
  _ -> noAdapter

-- | いちばん通りやすい取り方にする。「通常のブラウザが要る」と確かめた販路には、ブラウザと同じ指紋で当たる。
--
-- 段は、取りに行くかどうかを決めない（前に確かめたときの見込み）。決めるのは、取り方だけ
bestEffort :: Channel -> Channel
bestEffort c = case c.tier of
  BrowserNormal -> c {impersonate = True}
  _ -> c

-- | 個別ページのURLの形から、サイトを引く。
-- 支店（2nd STREET の楽天店など）は本店より形が細かいので、先に当たったものを優先する。
siteForUrl :: Text -> Maybe Channel
siteForUrl u =
  let matches = filter (`matchesItem` u) catalog
      branch = filter (\s -> s.adapter /= s.sid) matches
   in head branch <|> head matches
