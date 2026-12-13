-- | サーバ。ハンドラは、要求を effect の呼び出しに直すだけ。
module Meguri.Web.Server
  ( Env (..)
  , app
  ) where

import Data.Text qualified as T
import Meguri.Fetch.Http (Fetcher)
import Meguri.Judge (JevClient)
import Meguri.Ship (Pref)
import Meguri.Web.Api
import Meguri.Web.Conclude (most, runConclude)
import Meguri.Web.Effects
import Meguri.Web.Interpret (Interpreter, runEngine, runInterpret)
import Meguri.Web.Plan (checked)
import Meguri.Web.Store (Shelf, mostFindings, runStore, validId)
import Meguri.Web.Stream (source)
import Meguri.Web.Types
import Network.HTTP.Types (ResponseHeaders, status411, status413)
import Network.Wai (Middleware, RequestBodyLength (..), mapResponseHeaders, pathInfo, requestBodyLength, requestMethod, responseLBS)
import Polysemy (Embed, Sem, runM)
import Protolude hiding (Handler)
import Servant
import WaiAppStatic.Storage.Filesystem (defaultWebAppSettings)
import WaiAppStatic.Types (MaxAge (..), StaticSettings (..), unsafeToPiece)

data Env = Env
  { interpreter :: Interpreter
  , -- | スマートフィルターの頼み先（jev）。キーが無ければ無い
    jev :: Maybe JevClient
  , -- | プロセスで1つ。接続と、同時に取りに行く数（8本）を、全部の検索で分け合う
    fetcher :: Fetcher
  , -- | 配送先（MEGURI_PREF）
    pref :: Maybe Pref
  , -- | 画面（index.html・main.js）のあるフォルダ
    static :: FilePath
  , -- | 保存した検索の結果の置き場所
    shelf :: Shelf
  }

type Effects = '[Interpret, Conclude, Store, Engine, Embed IO]

run :: Env -> Sem Effects a -> IO a
run env = runM . runEngine env.jev env.fetcher env.pref . runStore env.shelf . runConclude env.interpreter . runInterpret env.interpreter

app :: Env -> Application
app env = secure . bounded $ (serve (Proxy :: Proxy Api) (plan :<|> conclude :<|> (save :<|> saved :<|> open :<|> forget) :<|> search :<|> files))
 where
  plan :: PlanReq -> Handler Interpretation
  plan req
    | T.null (T.strip req.text) = refuse "探す物を書く"
    | T.length req.text > 300 = refuse "文が長すぎる（300字まで）"
    | otherwise = liftIO (run env (interpretText (T.strip req.text)))
  conclude :: ConcludeReq -> Handler Conclusion
  conclude req
    | null req.findings = refuse "売り物が無い"
    | length req.findings > most = refuse ("売り物が多すぎる（" <> show most <> "件まで）")
    | T.length req.asked > 300 = refuse "文が長すぎる（300字まで）"
    | otherwise = case checked req.plan of
        Left why -> refuse why
        Right plan -> liftIO (run env (writeConclusion ConcludeReq {asked = req.asked, plan, findings = req.findings, total = max (length req.findings) req.total}))
  save :: SaveReq -> Handler SavedMeta
  save req
    | T.null (T.strip req.asked) = refuse "探した文が無い"
    | T.length req.asked > 300 = refuse "文が長すぎる（300字まで）"
    | null req.findings && null req.coverage = refuse "保存する結果が無い"
    | length req.findings > mostFindings = refuse ("売り物が多すぎる（" <> show mostFindings <> "件まで）")
    | otherwise = case checked req.interpretation.plan of
        Left why -> refuse why
        Right _ -> liftIO (run env (saveSearch req)) >>= either refuse pure
  saved :: Handler [SavedMeta]
  saved = liftIO (run env listSaved)
  open :: Text -> Handler Saved
  open sid
    | not (validId sid) = missing
    | otherwise = liftIO (run env (loadSaved sid)) >>= maybe missing pure
  forget :: Text -> Handler [SavedMeta]
  forget sid
    | not (validId sid) = missing
    | otherwise = liftIO (run env (deleteSaved sid >> listSaved))
  missing :: Handler a
  missing = throwError err404 {errBody = toS (encodeUtf8 ("その保存は無い（消したか、番号が違う）" :: Text)), errHeaders = [("Content-Type", "text/plain; charset=utf-8")]}
  search :: Plan -> Handler (SourceIO SearchEvent)
  search p = case checked p of
    Left why -> refuse why
    Right ok -> pure (source (\x sink -> run env (runSearch x sink)) ok)
  -- 断る理由は UTF-8 の本文で返す（文字列をそのまま ByteString にすると、日本語が壊れる）
  refuse :: Text -> Handler a
  refuse why = throwError err400 {errBody = toS (encodeUtf8 why), errHeaders = [("Content-Type", "text/plain; charset=utf-8")]}
  files = serveDirectoryWith ((defaultWebAppSettings env.static) {ssIndices = [unsafeToPiece "index.html"], ssMaxAge = NoMaxAge})

-- | 要求の本文は 64KB まで（計画は数百バイト、結論に渡す売り物40件で30KBほど）。
-- 保存だけは、検索の結果をまるごと受けるので 4MB まで（売り物160件と検索200行で 0.3MB ほど）。
-- 長さを言わない POST は受けない。
bounded :: Middleware
bounded inner req respond = case requestBodyLength req of
  KnownLength n
    | n > (if pathInfo req == ["api", "saved"] then 4194304 else 65536) -> respond (responseLBS status413 plain (toS (encodeUtf8 ("本文が大きすぎる" :: Text))))
    | otherwise -> inner req respond
  ChunkedBody
    | requestMethod req == "POST" -> respond (responseLBS status411 plain (toS (encodeUtf8 ("本文の長さ（Content-Length）が要る" :: Text))))
    | otherwise -> inner req respond

plain :: ResponseHeaders
plain = [("Content-Type", "text/plain; charset=utf-8")]

-- | 応答に付けるヘッダ。
--
-- * 画像は https だけ（ページの書き手が決めたURLで、平文や内部のホストを読みに行かない）。
-- * 画像やリンクの先に、このサーバのURLを参照元として渡さない。
-- * API は、このページからだけ呼べる（connect-src 'self'）。本文は JSON だけを受けるので、
--   ほかのサイトのページのスクリプトからは、ブラウザの事前の確認（CORS）を通らない。
--   ただし、?q= を付けた URL を開くと、その文で検索が始まる（リンクを踏ませれば、検索を1回起こせる）。
secure :: Middleware
secure inner req respond = inner req (respond . mapResponseHeaders (headers <>))
 where
  headers :: ResponseHeaders
  headers =
    [ ("Content-Security-Policy", "default-src 'self'; img-src https: data:; style-src 'self' 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
    , ("Referrer-Policy", "no-referrer")
    , -- 画面のファイルは、毎回サーバに確かめてから使う（入れ替えたあとに、古い画面が残らない）
      ("Cache-Control", "no-cache")
    , ("X-Content-Type-Options", "nosniff")
    ]
