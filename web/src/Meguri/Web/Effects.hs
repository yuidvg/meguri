{-# LANGUAGE TemplateHaskell #-}

-- | web がすることを、4つの effect に分ける。何をするかだけを書き、どうするかはインタプリタが決める。
--
-- * 'Interpret'：文を、検索の計画にする（本番は LLM。"Meguri.Web.Interpret"）
-- * 'Engine'：計画どおりに探す（本番は engine の searchWith）
-- * 'Conclude'：見つかった売り物から、結論を書く（本番は LLM。"Meguri.Web.Conclude"）
-- * 'Store'：検索の結果を保存する・読み出す（本番はサーバのフォルダ。"Meguri.Web.Store"）
module Meguri.Web.Effects
  ( Interpret (..)
  , interpretText
  , Engine (..)
  , runSearch
  , Conclude (..)
  , writeConclusion
  , Store (..)
  , saveSearch
  , listSaved
  , loadSaved
  , deleteSaved
  ) where

import Meguri.Search qualified as Search
import Meguri.Web.Types (Conclusion, ConcludeReq, Interpretation, Plan, SaveReq, Saved, SavedMeta)
import Polysemy
import Protolude

data Interpret m a where
  -- | 文を計画にする。解釈できなければ、文をそのまま検索語にした計画と、その理由を返す
  InterpretText :: Text -> Interpret m Interpretation

makeSem ''Interpret

data Engine m a where
  -- | 計画どおりに探す。途中の部品を受け口に渡し、最後に結果を返す
  RunSearch :: Plan -> (Search.Event -> IO ()) -> Engine m (Either Text Search.Report)

makeSem ''Engine

data Conclude m a where
  -- | 結論を書く。書けなければ、結論なしと、その理由を返す
  WriteConclusion :: ConcludeReq -> Conclude m Conclusion

makeSem ''Conclude

data Store m a where
  -- | 保存する。置けなければ（数の上限）、その理由
  SaveSearch :: SaveReq -> Store m (Either Text SavedMeta)
  -- | 保存したものの見出し。新しい順
  ListSaved :: Store m [SavedMeta]
  LoadSaved :: Text -> Store m (Maybe Saved)
  DeleteSaved :: Text -> Store m ()

makeSem ''Store
