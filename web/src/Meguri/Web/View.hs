-- | engine の結果（Report）を、画面に渡す値にする（純粋）。
--
-- 途中の結果も、最後の結果も、同じ Report からここを通して作る。
-- 言い方は engine の関数（"Meguri.Render"・"Meguri.Report"）を使い、ここでは作らない。
module Meguri.Web.View
  ( Snapshot (..)
  , emptySnapshot
  , snapshot
  , pending
  , changes
  , finding
  , safeImage
  ) where

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Meguri.Arrange qualified as A
import Meguri.Catalog (Channel (..), categoryName, lookupSite)
import Meguri.Fetch.Http (hostOf)
import Meguri.List (Lookup (..))
import Meguri.Read qualified as R
import Meguri.Render (linksOf, shippingShort, statusShort, stockShort)
import Meguri.Report (Why (..), unreadWhy)
import Meguri.Sanitize (publicUrl)
import Meguri.Search qualified as S
import Meguri.Site.Common (pointsNote)
import Meguri.Selection qualified as Sel
import Meguri.Types qualified as E
import Meguri.Web.Types
import Protolude

-- | ある時点の、画面に出すものの全部
data Snapshot = Snapshot
  { -- | 売り物。url が鍵
    findings :: Map Text Finding
  , -- | どこまで探したか。販路・語・新品か中古か、が鍵
    coverage :: Map (Text, Text, Market) Coverage
  , tally :: Tally
  }
  deriving stock (Eq, Show)

emptySnapshot :: Snapshot
emptySnapshot = Snapshot Map.empty Map.empty (Tally 0 0 [] [] 0 0)

-- | する検索の、まだ終わっていない行
pending :: Lookup -> Coverage
pending l =
  Coverage
    { site = l.channel.sid
    , siteName = l.channel.label
    , category = categoryName l.channel.category
    , icon = siteIcon l.channel
    , term = l.term
    , market = market l.market
    , status = Pending
    , statusText = ""
    , found = 0
    , links = []
    }

-- | Report（途中でも、最後でも）と、個別ページを読むことにした url から、画面に出すものを作る。
-- 1番目の引数は、する検索の全部（終わっていない行を出すため）
snapshot :: [Lookup] -> Set Text -> S.Report -> Snapshot
snapshot todo picked r =
  Snapshot
    { findings = Map.fromList [(x.url, x) | f <- r.findings, Just x <- [finding waiting unread f]]
    , coverage = Map.union (keyed (map coverage r.coverage)) (keyed (map pending todo))
    , tally =
        Tally
          { sighted = length r.sightings
          , accepted = length r.accepted.chosen
          , excluded = map excluded r.accepted.excluded
          , excludedAfterRead = [excluded e | e <- r.rechecked, e.count > 0]
          , toRead = Set.size picked
          , readDone = Set.size (Set.intersection picked done)
          }
    }
 where
  keyed cs = Map.fromList [((c.site, c.term, c.market), c) | c <- cs]
  unread = Map.fromList [(u.page.url, (unreadWhy u.did).short) | u <- r.unread]
  done = Set.fromList (map (\c -> c.page.url) r.checked <> Map.keys unread)
  waiting = picked `Set.difference` done
  excluded e = Excluded {by = e.by, count = e.count}

-- | 前に送ったものからの変化。変化が無ければ 'Nothing'
changes :: Snapshot -> Snapshot -> Maybe Changed
changes old new
  | null upsert && null remove && null coverage && old.tally == new.tally = Nothing
  | otherwise = Just Changed {upsert, remove, coverage, tally = new.tally}
 where
  upsert = Map.elems (Map.differenceWith keepIfChanged new.findings old.findings)
  remove = Map.keys (Map.difference old.findings new.findings)
  coverage = Map.elems (Map.differenceWith keepIfChanged new.coverage old.coverage)
  keepIfChanged :: Eq a => a -> a -> Maybe a
  keepIfChanged a b = if a == b then Nothing else Just a

-- | 結果の1件。売り物のURLが公開のホストのものでなければ、出さない。
--
-- 1番目は、読むことにして、まだ読めていない url。2番目は、読めなかった url と、その理由の言い方
finding :: Set Text -> Map Text Text -> A.Finding -> Maybe Finding
finding waiting unread f
  | not (publicUrl f.url) = Nothing
  | otherwise =
      Just
        Finding
          { url = f.url
          , site = f.site
          , siteName = maybe f.site (.label) channel
          , category = maybe "" (\c -> categoryName c.category) channel
          , icon = (channel >>= siteIcon) <|> iconAt f.url
          , name = f.name
          , image = f.image >>= safeImage
          , payable = E.unYen <$> f.payable
          , priceIncl = E.unYen <$> f.priceIncl
          , priceExcl = E.unYen <$> f.priceExcl
          , atLeast = E.unYen <$> A.lowerBound f
          , points = f.points
          , pointsSignedIn = isJust f.points && f.pointsNote == Just (pointsNote True)
          , shipping = shippingShort f.shipping
          , stock = stockShort f.stock
          , condition = f.condition
          , seller = f.seller
          , frame = frame f.frame
          , checking
          , checkingNote
          , bids
          , endsAt
          , duplicates = filter publicUrl f.duplicates
          , notes = f.notes
          , at = f.at
          }
 where
  channel = lookupSite f.site
  (checking, checkingNote)
    | f.fromPage = case f.confirmation of
        E.Confirmed -> (Confirmed, Nothing)
        E.Partial missing -> (Partial, Just (T.intercalate "・" missing <> "を読めなかった"))
        E.Unconfirmed -> (Partial, Just "サイトごとの読み方がまだ無いので、確認済みにしない")
    | Just why <- Map.lookup f.url unread = (Unread, Just why)
    | f.url `Set.member` waiting = (Waiting, Nothing)
    | otherwise = (NotRead, Nothing)
  (bids, endsAt) = case f.stock of
    Just (E.Auction n ends) -> (Just n, Just ends)
    _ -> (Nothing, Nothing)

-- | 画像のURLは、ページの書き手が自由に書ける。https の、公開のホストのものだけを通す
-- （利用者のブラウザに、手元や内部のホストを読みに行かせない）
safeImage :: Text -> Maybe Text
safeImage u = if "https://" `T.isPrefixOf` u && publicUrl u then Just u else Nothing

-- | 販路のアイコン：そのサイトの入口（無ければ検索のURL）のホストの favicon。
-- 利用者のブラウザが取りに行くので、画像と同じ決まり（https・公開のホスト）でふるう
siteIcon :: Channel -> Maybe Text
siteIcon c = (c.home <|> c.searchNew <|> c.searchUsed) >>= iconAt

iconAt :: Text -> Maybe Text
iconAt u = case hostOf u of
  "" -> Nothing
  h -> safeImage ("https://" <> h <> "/favicon.ico")

coverage :: E.Coverage -> Coverage
coverage c =
  Coverage
    { site = c.site
    , siteName = maybe c.site (.label) channel
    , category = maybe "" (\x -> categoryName x.category) channel
    , icon = channel >>= siteIcon
    , term = c.term
    , market = market c.market
    , status
    , statusText = statusShort c
    , found
    , links = filter publicUrl (linksOf c)
    }
 where
  channel = lookupSite c.site
  (status, found) = case E.statusOf c of
    E.Found n _ -> (Found, n)
    E.Zero -> (Zero, 0)
    E.Unfetched a -> (trouble a.outcome, 0)
    E.Unreadable -> (Failed, 0)
    -- 試しに取りに行った販路で読めなかったのは、失敗ではなく「まだ読めない」
    E.Unproven -> (Unreadable, 0)
    E.NotTried why -> (skipped why, 0)
  trouble = \case
    E.Blocked _ -> Blocked
    E.HostBlocked _ -> Blocked
    E.Stopped _ -> Stopped
    E.TimedOut -> TimedOut
    E.Failed _ -> Failed
    E.NotFound -> Failed
    E.Got -> Failed
  skipped = \case
    E.OutOfScope _ -> OutOfScope
    E.NeedsBrowser _ -> NeedsBrowser
    E.BlockedBefore _ _ -> BlockedBefore
    E.StoppedBefore _ _ -> StoppedBefore

market :: E.Market -> Market
market = \case
  E.New -> New
  E.Used -> Used

frame :: A.Frame -> Frame
frame = \case
  A.BuyNow -> BuyNow
  A.Bidding -> Bidding
  A.Flawed -> Flawed
  A.Secondhand -> Secondhand
  A.Gone -> Gone
