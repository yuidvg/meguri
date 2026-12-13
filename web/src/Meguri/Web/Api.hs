-- | web の API。型がそのまま、サーバと Elm のクライアントの決まりになる。
module Meguri.Web.Api
  ( PlanApi
  , SearchApi
  , ConcludeApi
  , SavedApi
  , CallApi
  , Api
  ) where

import Data.Text (Text)
import Meguri.Web.Types
import Servant

-- | 文を、検索の計画にする
type PlanApi = "api" :> "plan" :> ReqBody '[JSON] PlanReq :> Post '[JSON] Interpretation

-- | 計画どおりに探して、変化を1行ずつ流す（JSON Lines）。最後は EvFinished か EvFailed
type SearchApi = "api" :> "search" :> ReqBody '[JSON] Plan :> StreamPost NewlineFraming JSON (SourceIO SearchEvent)

-- | 見つかった売り物から、結論（どれを買うのがよいか）を書く
type ConcludeApi = "api" :> "conclude" :> ReqBody '[JSON] ConcludeReq :> Post '[JSON] Conclusion

-- | 検索の結果を保存する・一覧する・開く・消す。消すと、残りの一覧が返る
type SavedApi =
  "api" :> "saved" :> ReqBody '[JSON] SaveReq :> Post '[JSON] SavedMeta
    :<|> "api" :> "saved" :> Get '[JSON] [SavedMeta]
    :<|> "api" :> "saved" :> Capture "id" Text :> Get '[JSON] Saved
    :<|> "api" :> "saved" :> Capture "id" Text :> Delete '[JSON] [SavedMeta]

-- | 1回呼んで1つ返る API（Elm のクライアントを作るもの）
type CallApi = PlanApi :<|> ConcludeApi :<|> SavedApi

type Api = PlanApi :<|> ConcludeApi :<|> SavedApi :<|> SearchApi :<|> Raw
