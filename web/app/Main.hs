-- | meguri-web：meguri の Web 画面のサーバ
module Main (main) where

import Meguri.Fetch.Cookies (Cookies (..), readCookies)
import Meguri.Fetch.Http (newFetcher, withCookies)
import Meguri.Judge (JevClient (..), newJev)
import Meguri.Run (Paths (..), getPaths, purgeOld)
import Meguri.Ship (parsePref)
import Meguri.Web.Interpret (Interpreter (..), newInterpreter)
import Meguri.Web.Server (Env (..), app)
import Meguri.Web.Store (newShelf)
import Network.Wai.Handler.Warp qualified as Warp
import Options.Applicative
import Data.String (fromString)
import Protolude
import System.Directory (XdgDirectory (..), doesFileExist, getCurrentDirectory, getXdgDirectory)
import System.Environment (getExecutablePath, lookupEnv)
import System.FilePath (takeDirectory, (</>))
import System.IO (hSetEncoding, utf8)

data Opts = Opts
  { host :: Text
  , port :: Int
  , static :: Maybe FilePath
  , saved :: Maybe FilePath
  }

opts :: Parser Opts
opts =
  Opts
    <$> strOption (long "host" <> metavar "アドレス" <> value "127.0.0.1" <> help "待ち受けるアドレス（既定は 127.0.0.1。自分のサーバに置くなら、内側のネットワークのアドレス）。認証は無い")
    <*> option auto (long "port" <> metavar "番号" <> value 8790 <> help "待ち受けるポート（既定は 8790）")
    <*> optional (strOption (long "static" <> metavar "フォルダ" <> help "画面（index.html・main.js）のあるフォルダ。既定は MEGURI_WEB_STATIC、実行ファイルの隣の ../static、./web/frontend/static の順で探す"))
    <*> optional (strOption (long "saved" <> metavar "フォルダ" <> help "保存した検索の結果を置くフォルダ。既定は MEGURI_WEB_SAVED、無ければ ~/.local/share/meguri/saved"))

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  o <- execParser (info (opts <**> helper) (fullDesc <> progDesc "meguri の Web 画面。探す物を文で入れると、全販路の売り物を1つの一覧で出す。買わない。"))
  static <- findStatic o.static
  pref <- getPref
  key <- lookupEnv "OPENROUTER_API_KEY"
  model <- lookupEnv "MEGURI_PLAN_MODEL"
  interpreter <- newInterpreter (toS <$> key) (toS <$> model)
  -- スマートフィルターの頼み先（jev）。文の解釈と同じキーで呼ぶ。モデルは MEGURI_JEV_MODEL で変えられる
  jevModel <- lookupEnv "MEGURI_JEV_MODEL"
  jev <- traverse (\k -> newJev k (toS <$> mfilter (not . null) jevModel)) interpreter.key
  paths <- getPaths
  purgeOld paths
  -- 実行の記録（取ったページ）は書かない
  cookies <- getCookies
  fetcher <- maybe identity withCookies cookies <$> newFetcher paths.locksDir Nothing
  savedEnv <- lookupEnv "MEGURI_WEB_SAVED"
  savedDir <- maybe ((</> "saved") <$> getXdgDirectory XdgData "meguri") pure (o.saved <|> mfilter (not . null) savedEnv)
  shelf <- newShelf savedDir
  let settings = Warp.setHost (fromString (toS o.host)) (Warp.setPort o.port Warp.defaultSettings)
  hPutStrLn stderr ("meguri-web: http://" <> o.host <> ":" <> show o.port <> "/ で待ち受ける（画面：" <> toS static <> "、文の解釈：" <> maybe "しない（OPENROUTER_API_KEY が無い）" (const interpreter.model) interpreter.key <> "、スマートフィルター：" <> maybe "かけない（OPENROUTER_API_KEY が無い）" (\j -> j.model) jev <> "、保存：" <> toS savedDir <> "、Cookie：" <> maybe "なし" (\c -> show (length c.domains) <> " ドメイン") cookies <> "）")
  Warp.runSettings settings (app Env {interpreter, jev, fetcher, pref, static, shelf})
 where
  fail' :: Text -> IO a
  fail' msg = hPutStrLn stderr ("meguri-web: " <> msg) >> exitWith (ExitFailure 2)
  -- ログインした状態で読むための Cookie のファイル（MEGURI_COOKIES）。値は出さない
  getCookies =
    lookupEnv "MEGURI_COOKIES" >>= \case
      Nothing -> pure Nothing
      Just "" -> pure Nothing
      Just path -> readCookies path >>= either (\e -> fail' ("MEGURI_COOKIES：" <> e)) (pure . Just)
  getPref =
    lookupEnv "MEGURI_PREF" >>= \case
      Nothing -> pure Nothing
      Just "" -> pure Nothing
      Just v -> maybe (fail' "MEGURI_PREF は都道府県コード（01〜47）か都道府県名で書く") (pure . Just) (parsePref (toS v))
  findStatic given = do
    env <- lookupEnv "MEGURI_WEB_STATIC"
    exe <- getExecutablePath
    cwd <- getCurrentDirectory
    let candidates = catMaybes [given, mfilter (not . null) env] <> [takeDirectory (takeDirectory exe) </> "static", cwd </> "web" </> "frontend" </> "static"]
    found <- filterM (\d -> doesFileExist (d </> "index.html")) candidates
    case (given, found) of
      (Just d, f : _) | f == d -> pure d
      (Just d, _) -> fail' ("--static のフォルダに index.html が無い：" <> toS d)
      (Nothing, f : _) -> pure f
      (Nothing, []) -> fail' "画面のフォルダ（index.html）が見つからない。--static か MEGURI_WEB_STATIC で渡す"
