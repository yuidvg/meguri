-- | search の中身。形は「何を（'Query'）→ どこを（'Scope'）→ 結果（'Report'）」。'Effort' は、どこまでやるか。
--
-- @
-- scope.channels ─ カタログから選ぶ ─→ 当たる販路 ─┐
-- scope.markets ─────────────────────────────────┤
-- query.terms ───────────────────────────────────┴ lookups ─→ list ─→ どこまで探したか・一覧で見かけた売り物
-- query.accept ─ 見かけた売り物から選ぶ ─ cheapest ─→ 読むページ ─┐
-- scope.pages（名指し） ─────────────────────────────────────────┴ readPages ─→ 読めたもの・読めなかったもの
-- query.accept の条件 ─ 読めた値でもう一度 ─→ arrange ─→ Report
-- @
--
-- 結果は、'Request' と、そのときのサイトの中身だけで決まる。前に走らせた結果も、キャッシュも使わない。
module Meguri.Search
  ( Request (..)
  , Effort (..)
  , defaultEffort
  , Report (..)
  , Event (..)
  , search
  , searchWith
  , assemble
  ) where

import Control.Concurrent.Async (mapConcurrently)
import Data.List (nubBy, partition)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Time (addUTCTime, getCurrentTime)
import Meguri.Arrange (Finding (..), arrange)
import Meguri.Catalog (Channel)
import Meguri.Fetch.Http (Fetcher)
import Meguri.List (Lookup, listThen, lookups)
import Meguri.Query
import Meguri.Read
import Meguri.Render (troubleNote)
import Meguri.Scope (Scope (..), channelsIn)
import Meguri.Selection
import Meguri.Ship (Pref)
import Meguri.Types
import Protolude

data Request = Request
  { -- | 何を探すか
    query :: Query
  , -- | どこを探すか
    scope :: Scope
  , -- | どこまでやるか
    effort :: Effort
  }

data Effort = Effort
  { -- | 販路と新品・中古の組ごとに、安い順で何件の個別ページを読むか（0 なら一覧だけ）
    readsPerLookup :: Int
  , -- | 全体にかける時間の上限（秒）。過ぎたら、読めた分だけで返す
    within :: Int
  }

-- | 既定：個別ページは3件ずつ、全体で60秒まで
defaultEffort :: Effort
defaultEffort = Effort {readsPerLookup = 3, within = 60}

data Report = Report
  { -- | 当たった販路と、選び方が外した数
    channels :: Selected Channel
  , -- | どこまで探したか（検索1回につき1行）
    coverage :: [Coverage]
  , -- | 一覧で見かけた売り物の全部
    sightings :: [Sighting]
  , -- | そのうち、探している物と認めたものと、選び方が外した数
    accepted :: Selected Sighting
  , -- | 個別ページを読めたもの
    checked :: [Checked]
  , -- | 個別ページを読めなかったもの
    unread :: [Unread]
  , -- | 個別ページの値で、条件が外した数
    rechecked :: [Excluded]
  , -- | 重複を除いて、枠に分けたもの。個別ページを読んだものが先
    findings :: [Finding]
  }

-- | 途中でできた、結果の部品。'Report' を作る 'assemble' の引数と同じもので、できた順に出る。
-- 途中の結果がほしい側は、部品をためて 'assemble' にかける（まとめ方を、もう1組書かない）。
--
-- 出る順：'Chosen' が最初。検索1回については 'Looked' → 'Accepted' → 'Picked' → そのページの
-- 'PageChecked'・'PageUnread'。外のコマンドの判定があるときは、'Accepted' と 'Picked' は全部の一覧がそろってから1回。
data Event
  = -- | 当たる販路と、する検索が決まった
    Chosen (Selected Channel) [Lookup]
  | -- | 検索1回が終わった（取りに行かなかった販路の行も、ここに出る）
    Looked Coverage [Sighting]
  | -- | 見かけた売り物のうち、探している物と認めたもの
    Accepted (Selected Sighting)
  | -- | 個別ページを読むことにしたもの
    Picked [Page]
  | -- | 個別ページを1つ読めた
    PageChecked Checked
  | -- | 個別ページを1つ読めなかった
    PageUnread Unread

-- | 途中の部品を受け取らない 'searchWith'
search :: Ask -> Fetcher -> Maybe Pref -> Request -> IO (Either Text Report)
search = searchWith (const (pure ()))

-- | 判定（外のコマンド・jev）が失敗したら 'Left'（かけたことにして先へ進まない）。
--
-- 判定が無いか、1件ずつ決まる判定（jev。'rowwise'）だけなら、一覧が取れた販路から順に、選び方をかけて個別ページを
-- 読み始める（遅い販路の一覧を待たない）。外のコマンドの判定があるときは、全部の一覧がそろってから、まとめてかける。
--
-- 1番目の引数は、途中の部品（'Event'）の受け口。同時には呼ばない（1つずつ、順に呼ぶ）。
-- 受け口が例外を投げたら、取りに行くのをやめて、その例外を投げる（受け取る側がいなくなったら、検索も止まる）。
searchWith :: (Event -> IO ()) -> Ask -> Fetcher -> Maybe Pref -> Request -> IO (Either Text Report)
searchWith sink ask f pref req = do
  turn <- newMVar ()
  let emit e = withMVar turn (\() -> sink e)
  chosen <- channelsIn ask req.query.terms req.scope
  case chosen of
    Left e -> pure (Left e)
    Right channels -> do
      start <- getCurrentTime
      let deadline = Just (addUTCTime (fromIntegral req.effort.within) start)
          todo = lookups req.query.terms req.scope.markets channels.chosen
          accept = req.query.accept
          readAll pages = do
            unless (null pages) (emit (Picked pages))
            partitionEithers <$> mapConcurrently readOne pages
          readOne p = do
            r <- readPage f pref deadline p
            emit (either PageChecked PageUnread r)
            pure r
          readNamed = readAll req.scope.pages
          readCheapest = readAll . cheapest req.effort.readsPerLookup
          done accepted reads coverage sightings = Right (assemble accept channels accepted reads coverage sightings)
      emit (Chosen channels todo)
      if all (rowwise . (.by)) accept.judges
        then do
          let perLookup cov seen = do
                emit (Looked cov seen)
                -- 判定が無ければ、条件をかけるだけ（'select' は、判定が無いと何も頼まない）
                selected <- select ask seenRows accept ofSighting seen
                accepted <- either (throwIO . JudgeFailed) pure selected
                emit (Accepted accepted)
                reads <- readCheapest accepted.chosen
                pure (accepted, reads)
          r <- try (concurrently (listThen f deadline todo perLookup) readNamed)
          pure $ case r of
            Left (JudgeFailed e) -> Left e
            Right ((coverage, sightings, each), fromNamed) ->
              done (gather accept (map fst each)) (fromNamed <> mconcat (map snd each)) coverage sightings
        else do
          ((coverage, sightings, _), fromNamed) <- concurrently (listThen f deadline todo (\cov seen -> emit (Looked cov seen))) readNamed
          selected <- select ask seenRows accept ofSighting sightings
          case selected of
            Left e -> pure (Left e)
            Right accepted -> do
              emit (Accepted accepted)
              reads <- readCheapest accepted.chosen
              pure (done accepted (fromNamed <> reads) coverage sightings)

-- | 販路ごとにかけた判定の失敗。ほかの取得をやめて、'searchWith' の結果を 'Left' にする
newtype JudgeFailed = JudgeFailed Text
  deriving stock (Show)

instance Exception JudgeFailed

-- | 取ったものを、結果にまとめる（純粋）
assemble :: Selection Seen -> Selected Channel -> Selected Sighting -> ([Checked], [Unread]) -> [Coverage] -> [Sighting] -> Report
assemble accept channels accepted (checked0, unread0) coverage sightings =
  let -- 同じページを2回選んでいたら（検索語が複数のとき）、1つにする。名指しのページが先
      once :: (a -> Page) -> [a] -> [a]
      once page = nubBy ((==) `on` (\x -> (page x).url))
      checked = once (.page) checked0
      unread = [u | u <- once (.page) unread0, u.page.url `notElem` map (\c -> c.page.url) checked]
      (fromNamed, fromPicked) = partition (\c -> named c.page) checked
      -- 個別ページの値で、条件をもう一度かける（一覧と個別ページで価格が違うことがある）
      again = sift accept.criteria (\c -> ofReading c.page.sighting c.reading) fromPicked
      shown = fromNamed <> again.chosen
      -- 一覧の値からの変化と、うまくいかなかった取得（送料の問い合わせなど）は、その1件の注記に入れる
      drifts = Map.fromList [(c.reading.offer.url, c.drift <> map troubleNote (troubles c.attempts)) | c <- shown]
      readUrls = Set.fromList (map (\c -> c.page.url) checked)
      -- 読めなかったもの（ブラウザが要る・失敗）は、一覧の値のまま残す
      leftover = [s | s <- accepted.chosen, s.offer.url `Set.notMember` readUrls]
      findings = [e {notes = Map.findWithDefault [] e.url drifts <> e.notes} | e <- arrange (map (.reading) shown) leftover]
   in Report {channels, coverage, sightings, accepted, checked, unread, rechecked = again.excluded, findings}
