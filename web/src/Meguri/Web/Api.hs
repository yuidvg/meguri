-- | web の API。型がそのまま、サーバと Elm のクライアントの決まりになる。
module Meguri.Web.Api
  ( PlanApi
  , SearchApi
  , Api
  ) where

import Meguri.Web.Types
import Servant

-- | 文を、検索の計画にする
type PlanApi = "api" :> "plan" :> ReqBody '[JSON] PlanReq :> Post '[JSON] Interpretation

-- | 計画どおりに探して、変化を1行ずつ流す（JSON Lines）。最後は EvFinished か EvFailed
type SearchApi = "api" :> "search" :> ReqBody '[JSON] Plan :> StreamPost NewlineFraming JSON (SourceIO SearchEvent)

type Api = PlanApi :<|> SearchApi :<|> Raw
