-- | 検索の途中の部品をためて、変化を流す。
--
-- 途中の結果も、engine の assemble で作る（重複のまとめ方・枠・条件のかけ直しを、ここでもう1組書かない）。
-- ためるのは、この要求のあいだだけ。要求が終われば消える。
module Meguri.Web.Stream
  ( Parts (..)
  , noParts
  , collect
  , partial
  , source
  ) where

import Control.Concurrent.Async (AsyncCancelled (..), asyncWithUnmask)
import Control.Concurrent.STM
import Data.Set qualified as Set
import Meguri.Catalog (Channel, catalog)
import Meguri.List (Lookup)
import Meguri.Read qualified as R
import Meguri.Search qualified as S
import Meguri.Selection (Selected (..), Selection, gather)
import Meguri.Query (Seen)
import Meguri.Types qualified as E
import Meguri.Web.Plan (accept)
import Meguri.Web.Types
import Meguri.Web.View
import GHC.Clock (getMonotonicTime)
import Protolude
import Servant.Types.SourceT (SourceT (..), StepT (..))

-- | ためた部品。engine の assemble の引数と同じもの
data Parts = Parts
  { channels :: Selected Channel
  , todo :: [Lookup]
  , coverage :: [E.Coverage]
  , sightings :: [E.Sighting]
  , accepted :: [Selected E.Sighting]
  , -- | 個別ページを読むことにした url
    picked :: Set Text
  , checked :: [R.Checked]
  , unread :: [R.Unread]
  }

noParts :: Parts
noParts = Parts (Selected [] []) [] [] [] [] Set.empty [] []

-- | 部品を1つ足す（純粋）
collect :: S.Event -> Parts -> Parts
collect e p = case e of
  S.Chosen channels todo -> p {channels, todo}
  S.Looked c seen -> p {coverage = c : p.coverage, sightings = seen <> p.sightings}
  S.Accepted a -> p {accepted = a : p.accepted}
  S.Picked pages -> p {picked = p.picked <> Set.fromList (map (.url) pages)}
  S.PageChecked c -> p {checked = c : p.checked}
  S.PageUnread u -> p {unread = u : p.unread}

-- | ためた部品から、途中の結果を作る（純粋）
partial :: Selection Seen -> Parts -> S.Report
partial sel p = S.assemble sel p.channels (gather sel (reverse p.accepted)) (reverse p.checked, reverse p.unread) (reverse p.coverage) p.sightings

-- | 流れを作る。1番目の引数は、計画どおりに探すもの（途中の部品を受け口に渡し、最後に結果を返す）。
--
-- * 部品が届くたびに作り直すと重いので、作り直すのは 0.2秒に1回まで。前に流してから 0.2秒たっていれば、
--   待たずにすぐ流す（最初の結果を遅らせない）。流すのは変化だけ。
-- * 1.5秒なにも流すものが無ければ、'EvBeat' を流す（つながりが切れたことに早く気づくためと、
--   黙っているあいだにサーバが接続を切らないため）。
-- * 受け取る側がいなくなったら（流れが途中で捨てられたら）、検索を止める。止まるのは待たない。
source :: (Plan -> (S.Event -> IO ()) -> IO (Either Text S.Report)) -> Plan -> SourceT IO SearchEvent
source run plan = SourceT $ \k -> do
  parts <- newTVarIO noParts
  dirty <- newTVarIO False
  result <- newEmptyTMVarIO
  let sink e = atomically (modifyTVar' parts (collect e) >> writeTVar dirty True)
      finish = atomically . putTMVar result
      search =
        (run plan sink >>= finish . first ("判定が失敗したので、やめた。" <>)) `catch` \(e :: SomeException) ->
          -- 取り消されたときは、そのまま止まる。ほかの例外は、流れを閉じてから止まる。
          -- 例外の中身（手元のパスが入ることがある）は画面へ流さず、サーバの標準エラーに書く
          case fromException e of
            Just AsyncCancelled -> throwIO e
            Nothing -> do
              hPutStrLn stderr ("meguri-web: 検索の途中の例外：" <> (show e :: Text))
              finish (Left "検索の途中で止まった。")
              when (isJust (fromException e :: Maybe SomeAsyncException)) (throwIO e)
      sel = accept plan
      -- する検索が決まっていたら、最初に1回、その全部を流す
      begin started p rest
        | started || null p.todo = rest
        | otherwise = Yield (EvStarted (Started {coverage = map pending p.todo, catalog = length catalog})) rest
      -- 変化があれば流す
      step old new rest = maybe rest (\c -> Yield (EvChanged c) rest) (changes old new)
      loop started old sentAt = Effect $ do
        beat <- registerDelay 1500000
        next <-
          atomically $
            (Done <$> readTMVar result)
              `orElse` (readTVar dirty >>= \d -> if d then pure Tick else retry)
              `orElse` (readTVar beat >>= \b -> if b then pure Beat else retry)
        case next of
          Beat -> pure (Yield EvBeat (loop started old sentAt))
          Tick -> do
            -- 続けて届く部品を、まとめて1回で作り直す
            now <- getMonotonicTime
            let wait = 0.2 - (now - sentAt)
            when (wait > 0) (threadDelay (ceiling (wait * 1000000)))
            p <- atomically (writeTVar dirty False >> readTVar parts)
            let new = snapshot p.todo p.picked (partial sel p)
            at <- getMonotonicTime
            pure (begin started p (step old new (loop (started || not (null p.todo)) new at)))
          Done (Right report) -> do
            p <- readTVarIO parts
            let new = snapshot p.todo p.picked report
            pure (begin started p (step old new (Yield (EvFinished new.tally) Stop)))
          Done (Left why) -> pure (Yield (EvFailed (Failure why)) Stop)
  -- bracket の獲得はマスクの中なので、検索のスレッドではマスクを外す（取り消しと期限が、計算の途中でも届く）
  bracket (asyncWithUnmask (\unmask -> unmask search)) (void . forkIO . cancel) (\_ -> k (loop False emptySnapshot 0))

data Next = Beat | Tick | Done (Either Text S.Report)
