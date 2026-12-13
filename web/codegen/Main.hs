-- | Elm の型・デコーダ・エンコーダと、/api/plan・/api/conclude・/api/saved のクライアントを作る（Api/Generated.elm）。
--
-- /api/search は流れなので、クライアントは作らない（画面は fetch で1行ずつ読む）。流れる値の型とデコーダだけを作る。
module Main (main) where

import Meguri.Web.Api (CallApi)
import Meguri.Web.Types
import Protolude
import Servant.Elm

main :: IO ()
main = do
  args <- getArgs
  let dir = fromMaybe "web/frontend/src" (head args)
  generateElmModuleWith
    defElmOptions {urlPrefix = Static ""}
    ["Api", "Generated"]
    defElmImports
    dir
    [ DefineElm (Proxy :: Proxy PlanReq)
    , DefineElm (Proxy :: Proxy MarketChoice)
    , DefineElm (Proxy :: Proxy Plan)
    , DefineElm (Proxy :: Proxy Interpretation)
    , DefineElm (Proxy :: Proxy Market)
    , DefineElm (Proxy :: Proxy Frame)
    , DefineElm (Proxy :: Proxy Checking)
    , DefineElm (Proxy :: Proxy Finding)
    , DefineElm (Proxy :: Proxy StatusKind)
    , DefineElm (Proxy :: Proxy Coverage)
    , DefineElm (Proxy :: Proxy Excluded)
    , DefineElm (Proxy :: Proxy Tally)
    , DefineElm (Proxy :: Proxy Started)
    , DefineElm (Proxy :: Proxy Changed)
    , DefineElm (Proxy :: Proxy Failure)
    , DefineElm (Proxy :: Proxy SearchEvent)
    , DefineElm (Proxy :: Proxy ConcludeReq)
    , DefineElm (Proxy :: Proxy Part)
    , DefineElm (Proxy :: Proxy Conclusion)
    , DefineElm (Proxy :: Proxy SaveReq)
    , DefineElm (Proxy :: Proxy SavedMeta)
    , DefineElm (Proxy :: Proxy Saved)
    ]
    (Proxy :: Proxy CallApi)
