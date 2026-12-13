-- | 保存した検索の結果。サーバのフォルダに、1件を1つのファイルで置く。
--
-- ファイルは2行：1行目が見出し（'SavedMeta'）、2行目が中身（'SaveReq'）。一覧は1行目だけを読む。
-- サーバが持つ状態は、利用者が「保存」を押したものだけ。検索は、これまでどおり何も残さない。
--
-- 中身は画面から渡される（サーバは検索の結果を持っていない）。だから、置く前に 'tidy' で、
-- リンクと画像のURLを、検索の結果と同じ決まり（公開のホストの http(s)・画像は https）でふるう。
module Meguri.Web.Store
  ( Shelf (..)
  , newShelf
  , runStore
  , tidy
  , validId
  , mostSaved
  , mostFindings
  ) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Data.Aeson (decodeStrict', encode)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Time (defaultTimeLocale, formatTime, getCurrentTime)
import Data.Time.Clock (addUTCTime)
import Meguri.Sanitize (publicUrl)
import Meguri.Text (jstStamp)
import Meguri.Web.Effects (Store (..))
import Meguri.Web.Types
import Meguri.Web.View (safeImage)
import Polysemy (Embed, Member, Sem, embed, interpret)
import Protolude
import System.Directory (createDirectoryIfMissing, doesFileExist, listDirectory, removeFile, renameFile)
import System.FilePath (dropExtension, takeExtension, (</>))
import System.IO (IOMode (..), withBinaryFile)

-- | 保存の置き場所。書き込みは1つずつ（id の取り合いをしない）
data Shelf = Shelf
  { dir :: FilePath
  , lock :: MVar ()
  }

newShelf :: FilePath -> IO Shelf
newShelf dir = do
  createDirectoryIfMissing True dir
  Shelf dir <$> newMVar ()

-- | 置ける数。認証が無いので、届く人なら誰でも保存できる。ディスクを埋めさせない
mostSaved :: Int
mostSaved = 500

-- | 1件に入れられる売り物の数
mostFindings :: Int
mostFindings = 3000

runStore :: Member (Embed IO) r => Shelf -> Sem (Store ': r) a -> Sem r a
runStore shelf = interpret $ \case
  SaveSearch req -> embed (save shelf req)
  ListSaved -> embed (metas shelf)
  LoadSaved sid -> embed (load shelf sid)
  DeleteSaved sid -> embed (remove shelf sid)

-- | id は、保存した時刻（JST）から作る。ファイル名になるので、この形のものだけを受ける
validId :: Text -> Bool
validId t = not (T.null t) && T.length t <= 40 && T.all (\c -> isAsciiDigit c || c == '-') t
 where
  isAsciiDigit c = c >= '0' && c <= '9'

fileOf :: Shelf -> Text -> FilePath
fileOf shelf sid = shelf.dir </> (toS sid <> ".jsonl")

save :: Shelf -> SaveReq -> IO (Either Text SavedMeta)
save shelf req = withMVar shelf.lock $ \_ -> do
  have <- ids shelf
  if length have >= mostSaved
    then pure (Left ("保存が多すぎる（" <> show mostSaved <> "件まで）。古いものを消す"))
    else do
      now <- getCurrentTime
      let base = toS (formatTime defaultTimeLocale "%Y%m%d-%H%M%S" (addUTCTime (9 * 3600) now))
          taken = Set.fromList have
          sid = fromMaybe base (find (`Set.notMember` taken) (base : [base <> "-" <> show n | n <- [2 :: Int ..]]))
          kept = tidy req
          meta =
            SavedMeta
              { id = sid
              , asked = kept.asked
              , savedAt = jstStamp now
              , count = length kept.findings
              , cheapest = minimumMay (mapMaybe (.atLeast) kept.findings)
              }
          tmp = fileOf shelf sid <> ".tmp"
      -- 書き終えてから名前を付ける（書きかけのファイルを、一覧が読まない）
      BL.writeFile tmp (encode meta <> "\n" <> encode kept <> "\n")
      renameFile tmp (fileOf shelf sid)
      pure (Right meta)

-- | 保存したものの見出し。新しい順
metas :: Shelf -> IO [SavedMeta]
metas shelf = do
  have <- ids shelf
  found <- for have $ \sid ->
    (decodeStrict' <$> withBinaryFile (fileOf shelf sid) ReadMode BS.hGetLine) `catch` \(_ :: IOException) -> pure Nothing
  pure (sortOn (\m -> Down (m.savedAt, m.id)) (catMaybes found))

load :: Shelf -> Text -> IO (Maybe Saved)
load shelf sid
  | not (validId sid) = pure Nothing
  | otherwise = do
      there <- doesFileExist (fileOf shelf sid)
      if not there
        then pure Nothing
        else do
          body <- BS.readFile (fileOf shelf sid)
          pure $ case BC.lines body of
            (m : s : _) -> Saved <$> decodeStrict' m <*> decodeStrict' s
            _ -> Nothing

remove :: Shelf -> Text -> IO ()
remove shelf sid = when (validId sid) $ withMVar shelf.lock $ \_ ->
  removeFile (fileOf shelf sid) `catch` \(_ :: IOException) -> pure ()

ids :: Shelf -> IO [Text]
ids shelf = do
  names <- listDirectory shelf.dir
  pure [sid | n <- names, takeExtension n == ".jsonl", let sid = toS (dropExtension n), validId sid]

-- | 置く前にふるう。リンクになるURLは公開のホストの http(s) だけ、画像は https だけ。
-- 結論の指し示しは、残った売り物を指すものだけ。
tidy :: SaveReq -> SaveReq
tidy req =
  SaveReq
    { asked = T.take 300 req.asked
    , interpretation = req.interpretation
    , findings
    , coverage = [(c :: Coverage) {links = filter publicUrl c.links, icon = c.icon >>= safeImage} | c <- req.coverage]
    , tally = req.tally
    , conclusion = pointed <$> req.conclusion
    }
 where
  findings =
    [ (f :: Finding) {image = f.image >>= safeImage, icon = f.icon >>= safeImage, duplicates = filter publicUrl f.duplicates}
    | f <- take mostFindings req.findings
    , publicUrl f.url
    ]
  urls = Set.fromList (map (.url) findings)
  pointed c = (c :: Conclusion) {paragraphs = map (filter here) c.paragraphs}
  here = \case
    Mention u -> Set.member u urls
    Say _ -> True
