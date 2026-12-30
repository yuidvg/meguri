-- | Elm の型・デコーダ・エンコーダと、/api/plan・/api/conclude・/api/saved のクライアントを作る（Api/Generated.elm）。
--
-- 同じ出力先の channels.json に、Workers で使う検索の定義も書く。
-- /api/search は流れなので、クライアントは作らない（画面は fetch で1行ずつ読む）。流れる値の型とデコーダだけを作る。
module Main (main) where

import Data.Aeson (encode, object, (.=))
import Data.ByteString.Lazy qualified as BL
import Meguri.Catalog qualified as C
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
  -- Workers 版も同じカタログを使う。送料や判定のための秘密情報は含めない。
  let channels =
        [ object
            [ "id" .= c.sid, "name" .= c.label, "category" .= C.categoryName c.category
            , "adapter" .= c.adapter, "new" .= c.searchNew, "used" .= c.searchUsed
            , "enc" .= (show c.enc :: Text), "home" .= c.home, "note" .= c.searchNote
            , "kinds" .= map (show :: C.SiteKind -> Text) c.kinds
            , "tier" .= C.tierLabel c.tier, "referer" .= c.referer
            , "post" .= fmap (\p -> object ["body" .= p.pbody, "headers" .= p.pheaders]) c.searchPost
            , "patterns" .= c.itemPatterns, "widen" .= c.widenCodes
            ]
        | c <- C.catalog
        ]
  BL.writeFile (dir <> "/Api/channels.json") ("[\n" <> BL.intercalate ",\n" (map encode channels) <> "\n]\n")
