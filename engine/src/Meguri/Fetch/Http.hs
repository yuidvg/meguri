-- | ページの取得。応答はキャッシュしない。
--
-- 同じホストへは、ほかの meguri のプロセスとあわせて同時に1本、間隔は2秒以上（'takeTurn'）。
-- 全体の同時数は、プロセスごとに8。
--
-- 取りに行く方法は2つ。ふつうは http-client。カタログでブラウザの指紋の決まり（'impersonate'）を
-- 立てた販路は、Chrome などと同じ TLS・HTTP の指紋を持つ curl-impersonate をサブプロセスで動かす
-- （'impOnce'）。その販路では、Chrome のものと同じ User-Agent を名乗る。
--
-- 403・429・ボット確認・Access Denied の応答はブロックとして、その事実（'Block'）を返す。
-- Akamai の bm-verify の待ちページ（ブラウザで自動確認を待たないと開けない）は、停止として返す。
--
-- 取りに行くところは、どれも 'attempt' を通す（検索の1ページ目・続き・語を広げた検索・個別ページ・送料の問い合わせ・診断）。
-- 取りに行ったことと、その結果（'Attempt'）が、必ず1つ返る。
module Meguri.Fetch.Http
  ( Fetcher
  , newFetcher
  , withCookies
  , signedIn
  , takeTurn
  , cooldown
  , Fetched (..)
  , Loaded (..)
  , attempt
  , page
  , pageFor
  , searchReq
  , Req (..)
  , PostBody (..)
  , hostOf
  , blockSign
  , blockOf
  , PageClass (..)
  , classify
  , userAgent
  , impName
  ) where

import Control.Concurrent.STM
import Control.Exception (try)
import Crypto.Hash.SHA256 qualified as SHA256
import Data.ByteString qualified as BS
import Data.ByteString.Base16 qualified as B16
import Data.ByteString.Lazy qualified as BL
import Data.List (lookup)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime, diffUTCTime, getCurrentTime)
import Meguri.Catalog (Channel (..), PostSpec (..))
import Meguri.Extract.Html (parse, titleText)
import Meguri.Fetch.Cookies (Cookies (..), appliesTo, noCookies)
import Meguri.Fetch.Encoding (decodeBody)
import Meguri.Sanitize (publicUrl)
import Meguri.Text (clean, jstStamp)
import Meguri.Types (Attempt (..), Block (..), Outcome (..), Role)
import Network.HTTP.Client
import Data.Default (def)
import Network.Connection (TLSSettings (..))
import Network.HTTP.Client.TLS (mkManagerSettings)
import Network.TLS qualified as TLS
import Data.String (String, fromString)
import Network.HTTP.Types (HeaderName, ResponseHeaders, statusCode)
import Protolude hiding (try)
import System.Directory (createDirectoryIfMissing, doesFileExist, findExecutable, getTemporaryDirectory, removeFile)
import System.Environment (getEnvironment, getExecutablePath)
import System.Exit (ExitCode (..))
import System.FilePath ((</>), takeDirectory)
import System.FileLock (SharedExclusive (..), lockFile, unlockFile)
import System.IO (hClose, openBinaryTempFile)
import System.Process (readProcessWithExitCode)
import System.Timeout (timeout)

-- | Chrome と同じ身なりで名乗る。ブラウザと同様の UA で、curl-impersonate の販路と同じ顔になる
userAgent :: Text
userAgent =
  -- curl-impersonate（curl_chrome136）が名乗るものと同じ。Windows の Chrome を名乗ると、
  -- Yahoo!ショッピングの検索が HTTP 500 を返した（2026-12-13 に確かめた）
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36"

-- | curl-impersonate の、Chrome 136 相当の指紋（2026-11-26 に、403 が出ていた販路で確かめた）
impName :: Text
impName = "chrome136"

data Fetcher = Fetcher
  { manager :: Manager
  , -- | プロセスの中で、ホストごとに順番を待つ
    hosts :: TVar (Map Text (TMVar ()))
  , -- | 同時に取りに行く数の枠。同じホストへは1本ずつなので、ここで縛るのは、当たるホストの数
    slots :: QSem
  , -- | 取り終わって、間隔が空くのを待っているホストの数（'cooldown' が見る）
    cooling :: TVar Int
  , -- | ホストごとのロックファイルを置く場所。ほかの meguri のプロセスと分け合う
    locksDir :: FilePath
  , -- | 取ったページを置く場所（実行の記録）
    pagesDir :: Maybe FilePath
  , -- | ログインした状態で読むための Cookie（利用者が置いたファイル。無ければ空）
    cookies :: Cookies
  }

newFetcher :: FilePath -> Maybe FilePath -> IO Fetcher
newFetcher locksDir pagesDir = do
  -- Extended Main Secret に対応していないサーバー（hands.net など）にもつなぐ。
  -- tls の既定は「必須」だが、ブラウザや curl と同じく「あれば使う」にする。証明書の検証は外さない。
  let supported = def {TLS.supportedExtendedMainSecret = TLS.AllowEMS}
  manager <- newManager (mkManagerSettings (TLSSettingsSimple False False False supported) Nothing)
  hosts <- newTVarIO Map.empty
  slots <- newQSem 32
  cooling <- newTVarIO 0
  pure Fetcher {cookies = noCookies, ..}

-- | Cookie を持たせる。ドメインの合うホストへの取得に付く
withCookies :: Cookies -> Fetcher -> Fetcher
withCookies c f = f {cookies = c}

-- | そのURLへの取得に、Cookie が付くことがあるか（ログインした状態の表示かもしれない）
signedIn :: Fetcher -> Text -> Bool
signedIn f u = appliesTo f.cookies (hostOf u)

data Fetched = Fetched
  { url :: Text
  , status :: Int
  , contentType :: Maybe Text
  , headers :: ResponseHeaders
  , body :: ByteString
  , fetchedAt :: UTCTime
  }

-- | 取れなかった理由
data FetchError
  = -- | ブロックされた
    FetchBlocked Block
  | -- | つながらない・応答がない・URLの形が正しくない など
    FetchFailed Text
  deriving stock (Eq, Show)

hostOf :: Text -> Text
hostOf u = case T.splitOn "/" u of
  (_ : "" : h : _) -> h
  _ -> u

-- | 同じホストへの取得の間隔（秒）
minInterval :: Int
minInterval = 2

-- | POST で送る本文（JSON など）。ヘッダは Content-Type 以外の分（Storefront の token など）
data PostBody = PostBody
  { contentType :: Text
  , body :: Text
  , headers :: [(Text, Text)]
  }

-- | 取りに行くもの
data Req = Req
  { url :: Text
  , -- | 読み取り専用の POST（フォーム。カタログに載せたものだけ）。フォームの中身
    form :: Maybe [(Text, Text)]
  , -- | 読み取り専用の POST（JSON などの本文。フォームは 'form'）
    post :: Maybe PostBody
  , -- | ブラウザと同じ指紋で取る（'impName'）。カタログで指紋の決まりを立てた販路
    impersonate :: Maybe Text
  , -- | 配送先などを含む。実行の記録のページに残さない
    private :: Bool
  , -- | Referer として送る値。送らないと個別ページを黙るサイトがある（遮断くん。2026-12-05 に確かめた）
    referer :: Maybe Text
  }

-- | ふつうのページ（GET。実行の記録に残してよいもの）
page :: Text -> Req
page u = Req u Nothing Nothing Nothing False Nothing

-- | 販路の決まり（指紋・Referer）を借りて、ページを取りに行く
pageFor :: Channel -> Text -> Req
pageFor c u =
  (page u)
    { impersonate = if c.impersonate then Just impName else Nothing
    , referer = c.referer
    }

-- | 検索のURLと語から、取りに行くもの。POST のひな形（'PostSpec'）がある販路は、語を本文に入れて POST する
searchReq :: Channel -> Text -> Text -> Req
searchReq c q u =
  (pageFor c u)
    { post =
        (\ps -> PostBody "application/json" (T.replace "{q}" (jsonString q) ps.pbody) ps.pheaders)
          <$> c.searchPost
    }

-- | JSON の文字列の中身に直す（囲みの " は入れない）。「{q}」のひな形に入れる
jsonString :: Text -> Text
jsonString = T.concatMap esc
 where
  esc c
    | c == '"' || c == '\\' = "\\" <> T.singleton c
    | isControl c = ""
    | otherwise = T.singleton c

-- | 取れたページの中身（文字コードを直したもの）
data Loaded = Loaded
  { text :: Text
  , -- | HTTP の状態コード
    status :: Int
  , -- | 取った時刻（JST）
    at :: Text
  }

-- | 1ページを取りに行く。取得（'Attempt'）と、取れたならページの中身を返す。
--
-- 中身が返るのは、読めるページ（'Got'）と 404（'NotFound'）のとき。0件のページを 404 で返すサイトがあるので、404 も読ませる。
-- 期限があれば、過ぎたところでやめて 'TimedOut' とする（順番を待っているあいだも数える）。
-- 配送先を含む問い合わせ（'private'）は、URL の ? より前だけを取得に残す。
attempt :: Fetcher -> Maybe UTCTime -> Role -> Req -> IO (Attempt, Maybe Loaded)
attempt f deadline role req = do
  r <- within (fetchReq f req)
  now <- jstStamp <$> getCurrentTime
  let shown = if req.private then T.takeWhile (/= '?') req.url else req.url
      made at outcome = Attempt {role, url = shown, at, outcome, listed = Nothing}
  pure $ case r of
    Nothing -> (made now TimedOut, Nothing)
    Just (Left (FetchBlocked b)) -> (made b.at (Blocked (Block shown b.status b.reason b.title b.server b.retryAfter b.at)), Nothing)
    Just (Left (FetchFailed e)) -> (made now (Failed e), Nothing)
    Just (Right p) ->
      let text = snd (decodeBody p.contentType p.body)
          at = jstStamp p.fetchedAt
          loaded = Just (Loaded text p.status at)
       in case classify p.status text of
            PageOk -> (made at Got, loaded)
            PageNotFound -> (made at NotFound, loaded)
            PageStopped why -> (made at (Stopped why), Nothing)
            PageError why -> (made at (Failed why), Nothing)
 where
  within act = case deadline of
    Nothing -> Just <$> act
    Just d -> do
      now <- getCurrentTime
      let left = realToFrac (diffUTCTime d now) :: Double
      if left <= 0 then pure Nothing else timeout (ceiling (left * 1000000)) act

fetchReq :: Fetcher -> Req -> IO (Either FetchError Fetched)
fetchReq f r
  | not (publicUrl r.url) = pure (Left (FetchFailed "公開のホストのURLではないので、取りに行かない"))
  | otherwise = fetchPublic f r

fetchPublic :: Fetcher -> Req -> IO (Either FetchError Fetched)
fetchPublic f req = do
  -- 全体の枠は、ホストの順番が来てから取る。指紋の決まりを立てた販路は、curl-impersonate で取る
  let act = case req.impersonate of
        Just imp -> impFetch f imp req
        Nothing -> once503 (bracket_ (waitQSem f.slots) (signalQSem f.slots) (request f req))
  r <- takeTurn f (hostOf req.url) act
  -- Cookie を付けて取ったページ（ログインした人の表示）は、実行の記録に残さない
  unless (req.private || signedIn f req.url) $ for_ r $ \p -> for_ f.pagesDir $ \d -> do
    createDirectoryIfMissing True d
    BS.writeFile (d </> pageName req <> ".html") p.body
  pure $ case r of
    Left e -> Left (FetchFailed e)
    Right p -> maybe (Right p) (Left . FetchBlocked) (blockOf p)

-- | ブラウザと同じ指紋で取る（'impOnce'）。403・429 は待つ時間をずらしながら3回まで取り直す
-- （ときどき 403 を出す販路がある。2秒・4秒・8秒置いても同じなら、ブロックとして返る）
impFetch :: Fetcher -> Text -> Req -> IO (Either Text Fetched)
impFetch f _ req = bracket_ (waitQSem f.slots) (signalQSem f.slots) (go (3 :: Int))
 where
  go n = do
    r <- impOnce f.cookies req
    case r of
      Right p | p.status `elem` [403, 429], n > 0 -> threadDelay (minInterval * 2 ^ (3 - n) * 1000000) >> go (n - 1)
      _ -> pure r

-- | curl-impersonate のサブプロセス1回
impOnce :: Cookies -> Req -> IO (Either Text Fetched)
impOnce cookies req = do
  env <- getEnvironment
  mbin <- case lookup "MEGURI_IMPERSONATE_BIN" (env :: [(String, String)]) of
    Just b | not (null b) -> pure (Just b)
    _ -> impBin
  case mbin of
    Nothing -> pure (Left "curl-impersonate（curl_chrome136 など）が見つからない（MEGURI_IMPERSONATE_BIN・PATH・実行ファイルと同じ場所）")
    Just b -> do
      tmp <- getTemporaryDirectory
      withTmp tmp "" $ \hdrs ->
        withTmp tmp (maybe "" (encodeUtf8 . (.body)) req.post) $ \postFile ->
          withTmp tmp "" $ \bodyFile -> runCurl env b hdrs postFile bodyFile
 where
  withTmp :: FilePath -> ByteString -> (FilePath -> IO a) -> IO a
  withTmp dir bs act = do
    (p, h) <- openBinaryTempFile dir "meguri-imp"
    BS.hPut h bs
    hClose h
    act p `finally` removeFile p
  runCurl :: [(String, String)] -> FilePath -> FilePath -> FilePath -> FilePath -> IO (Either Text Fetched)
  runCurl env b hdrs postFile bodyFile = do
    let proxy :: [String]
        proxy = maybe [] (\x -> ["-x", x]) (lookup "MEGURI_PROXY" env)
        -- Cookie はファイルのまま渡す。curl が、ドメインの合う Cookie だけを付ける（転送先でも見直す）
        cookieArgs :: [String]
        cookieArgs = maybe [] (\p -> ["-b", p]) cookies.file
        postArgs = case req.post of
          Nothing -> []
          Just p ->
            ["--data-binary", "@" <> postFile]
              <> concat [["-H", toS (k <> ": " <> v)] | (k, v) <- ("Content-Type", p.contentType) : p.headers]
        refererArgs = maybe [] (\v -> ["-H", "Referer: " <> toS v]) req.referer
        args =
          [ "-sS"
          , "-L"
          , "--compressed"
          , "--max-redirs", "10"
          , "--max-time", "20"
          , "-D", hdrs
          , "-o", bodyFile
          , "-w", "%{http_code}\t%{content_type}"
          ]
            <> postArgs
            <> refererArgs
            <> proxy
            <> cookieArgs
            <> [toS req.url]
    (code, out, err) <- readProcessWithExitCode b args ""
    now <- getCurrentTime
    case code of
      ExitSuccess -> do
        let (codeS, ctS) = T.breakOn "\t" (T.strip (toS out))
        hdrsRaw <- BS.readFile hdrs
        body <- BS.readFile bodyFile
        pure $
          Right
            Fetched
              { url = req.url
              , status = fromMaybe 0 (readMaybe (T.filter isDigit codeS) :: Maybe Int)
              , contentType = let c = T.strip (T.drop 1 ctS) in if T.null c then Nothing else Just c
              , headers = impHeaders hdrsRaw
              , body
              , fetchedAt = now
              }
      ExitFailure n -> pure (Left (impError n (T.take 120 (toS err))))

-- | curl-impersonate の実行ファイル（curl_chrome136 など）。
-- 環境変数 MEGURI_IMPERSONATE_BIN → PATH → 実行ファイル（meguri）と同じ場所（nix の包みで入っている）
impBin :: IO (Maybe FilePath)
impBin = do
  fromPath <- findExecutable ("curl_" <> toS impName)
  case fromPath of
    Just _ -> pure fromPath
    Nothing -> do
      beside <- (</> ("curl_" <> toS impName)) . takeDirectory <$> getExecutablePath
      bool Nothing (Just beside) <$> doesFileExist beside

-- | curl の終了コードの言い方
impError :: Int -> Text -> Text
impError n err
  | n == 28 = "応答なし（--max-time 20秒）"
  | n == 6 = "名前が解決できない：" <> err
  | n == 7 = "接続できない：" <> err
  | n `elem` [35, 56] = "TLS などの接続の失敗：" <> err
  | otherwise = "curl の失敗（終了コード " <> show n <> "）：" <> err

-- | curl の -D の出力（応答ヘッダ）→ 'ResponseHeaders'。転送（-L）が続いたときは、最後の応答だけ
-- 名前は決め打ちの分だけ読む（Server・Retry-After など）。ほかのヘッダを読むようになったら足す
impHeaders :: ByteString -> ResponseHeaders
impHeaders raw =
  [ (name, encodeUtf8 (T.strip (T.drop 1 v)))
  | l <- lastBlock
  , let (k, v) = T.breakOn ":" (T.strip l)
  , Just name <- [impHeaderName (T.toLower k)]
  , not (T.null v)
  ]
 where
  ls = T.lines (TE.decodeLatin1 raw)
  -- 最後の応答のブロック（HTTP/x の行から、次の HTTP/x の手前まで）
  lastBlock = reverse (takeWhile (not . ("HTTP/" `T.isPrefixOf`) . T.strip) (reverse ls))
  impHeaderName = \case
    "server" -> Just "Server"
    "retry-after" -> Just "Retry-After"
    "content-type" -> Just "Content-Type"
    "location" -> Just "Location"
    "date" -> Just "Date"
    _ -> Nothing

-- | 同じホストへは、ほかの meguri のプロセスとあわせて同時に1本、前の取得が終わってから2秒以上空ける。
--
-- プロセスの中ではホストごとの 'TMVar' で、プロセスの間ではホストごとのロックファイル（flock）で順番を待つ。
-- 取り終わってから2秒たつまでロックを放さないので、前の取得の時刻をどこにも書かずに済む。
-- プロセスが途中で終わっても、ロックは OS が外す。
--
-- 結果は、取り終わったらすぐ返す。2秒待ってロックを放すのは、別のスレッドがする
-- （呼んだ側が取り消されても・期限が来ても、間隔は縮まない）。
-- プロセスを終える前には 'cooldown' で、その2秒が過ぎるのを待つ（待たずに終わると、OS がロックを外し、
-- 次の meguri が間隔を空けずに同じホストへ当たる）。
takeTurn :: Fetcher -> Text -> IO a -> IO a
takeTurn f host act = do
  local <- atomically $ do
    m <- readTVar f.hosts
    case Map.lookup host m of
      Just l -> pure l
      Nothing -> do
        l <- newTMVar ()
        writeTVar f.hosts (Map.insert host l m)
        pure l
  mask $ \restore -> do
    atomically (takeTMVar local)
    held <- try (createDirectoryIfMissing True f.locksDir >> lockFile (f.locksDir </> lockName host) Exclusive)
    case held of
      Left (e :: SomeException) -> atomically (putTMVar local ()) >> throwIO e
      Right l -> do
        let cool = do
              atomically (modifyTVar' f.cooling (+ 1))
              void . forkIO $
                threadDelay (minInterval * 1000000)
                  `finally` (unlockFile l >> atomically (putTMVar local () >> modifyTVar' f.cooling (subtract 1)))
        restore act `finally` cool

-- | 取り終わったホストの全部で、間隔の2秒が過ぎるのを待つ。プロセスを終える前に呼ぶ
cooldown :: Fetcher -> IO ()
cooldown f = atomically (readTVar f.cooling >>= check . (== 0))

-- | ロックファイルの名前。ホスト名の英数字・点・ハイフンだけを使う
lockName :: Text -> FilePath
lockName = toS . T.map (\c -> if isAscii c && (isAlphaNum c || c == '.' || c == '-') then c else '_') . T.toLower

-- | 503 は一度だけ、5秒待って取り直す（楽天は、続けて検索すると503が出る）
once503 :: IO (Either Text Fetched) -> IO (Either Text Fetched)
once503 act = do
  r <- act
  case r of
    Right p | p.status == 503 -> threadDelay 5000000 >> act
    _ -> pure r

-- | 実行の記録に置くページの名前：URL（POST ならフォームの中身も）の SHA-256
pageName :: Req -> FilePath
pageName r =
  toS . TE.decodeLatin1 . B16.encode . SHA256.hash . encodeUtf8 $
    r.url
      <> maybe "" (\kvs -> "\n" <> T.intercalate "&" [k <> "=" <> v | (k, v) <- kvs]) r.form
      <> maybe "" (\p -> "\n" <> p.contentType <> "\n" <> p.body) r.post

request :: Fetcher -> Req -> IO (Either Text Fetched)
request f r = case parseRequest (toS r.url) of
  Nothing -> pure (Left "URLの形が正しくない")
  Just req0 -> do
    let u = r.url
        withForm = case r.form of
          Just kvs -> urlEncodedBody [(encodeUtf8 k, encodeUtf8 v) | (k, v) <- kvs]
          Nothing -> identity
        withPost = case r.post of
          Nothing -> identity
          Just p ->
            \rq ->
              rq
                { requestBody = RequestBodyBS (encodeUtf8 p.body)
                , requestHeaders =
                    [(name k, encodeUtf8 v) | (k, v) <- ("Content-Type", p.contentType) : p.headers]
                      <> requestHeaders rq
                }
        refererHeaders = maybe [] (\v -> [("Referer", encodeUtf8 v)]) r.referer
        req =
          (withForm . withPost)
            req0
            { requestHeaders =
                [ ("User-Agent", encodeUtf8 userAgent)
                , ("Accept", "text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8")
                , ("Accept-Language", "ja,en;q=0.5")
                ]
                    <> refererHeaders
            , responseTimeout = responseTimeoutMicro 20000000
            , -- ドメインの合う Cookie だけが付く（http-client が、転送のたびに見直す）
              cookieJar = Just f.cookies.jar
            }
    r <- try (httpLbs req f.manager)
    now <- getCurrentTime
    pure $ case r of
      Left (e :: HttpException) -> Left (describe e)
      Right resp ->
        Right
          Fetched
            { url = u
            , status = statusCode (responseStatus resp)
            , contentType = TE.decodeLatin1 <$> lookup "Content-Type" (responseHeaders resp)
            , headers = responseHeaders resp
            , body = BL.toStrict (responseBody resp)
            , fetchedAt = now
            }
 where
  describe = \case
    HttpExceptionRequest _ c -> case c of
      ResponseTimeout -> "応答なし（20秒）"
      ConnectionTimeout -> "接続できない（時間切れ）"
      ConnectionFailure _ -> "接続できない"
      TooManyRedirects _ -> "転送が多すぎる"
      InternalException e -> "TLS などの接続の失敗：" <> T.take 80 (show e)
      other -> T.take 80 (show other)
    InvalidUrlException _ why -> "URLの形が正しくない：" <> toS why

-- | ヘッダの名前。文字列から作る（動的な名前の POST のヘッダなど）
name :: Text -> HeaderName
name k = fromString (T.unpack k)

-- | ブロックの応答か（純粋）。403・429か、ページの頭にボット確認・Access Denied の目印があればブロック。
-- ブロックなら、根拠（「HTTP 403」「ページに「Access Denied」」など）を返す
blockSign :: Int -> Text -> Maybe Text
blockSign status bodyText = case byStatus <> byMark of
  [] -> Nothing
  signs -> Just (T.intercalate "・" signs)
 where
  byStatus = ["HTTP " <> show status | status `elem` [403, 429]]
  byMark = ["ページに「" <> m <> "」" | m <- take 1 (filter (`T.isInfixOf` T.take 6000 bodyText) botMarks)]
  botMarks =
    [ "Access Denied"
    , "Pardon Our Interruption"
    , "Just a moment..."
    , "/sorry/index"
    , "g-recaptcha"
    , "captcha-delivery"
    , "Anti-bot check"
    , "ロボットではありません"
    ]

-- | 取ったページがブロックの応答なら、その事実（純粋）
blockOf :: Fetched -> Maybe Block
blockOf p = do
  let text = snd (decodeBody p.contentType p.body)
  reason <- blockSign p.status text
  pure
    Block
      { url = p.url
      , status = p.status
      , reason
      , title = clean 120 <$> titleText (parse (T.take 6000 text))
      , server = header "Server"
      , retryAfter = header "Retry-After"
      , at = jstStamp p.fetchedAt
      }
 where
  header name = clean 80 . TE.decodeLatin1 <$> lookup name p.headers

-- | ブロックでなかった応答の分け方
data PageClass
  = PageOk
  | PageNotFound
  | PageStopped Text
  | PageError Text
  deriving stock (Eq, Show)

-- | 応答を分ける（純粋）。メンテナンスは停止。ブロックは、ここに来る前に取得が分ける（'blockOf'）
classify :: Int -> Text -> PageClass
classify status bodyText
  | "bm-verify" `T.isInfixOf` top = PageStopped "自動確認の待ちページ（Akamai bm-verify。ブラウザで開くと自動で通過する）"
  | maintenance && (status >= 500 || T.length bodyText < 20000) = PageStopped "メンテナンスのページ"
  | status == 404 = PageNotFound
  | status >= 200 && status < 300 = PageOk
  | otherwise = PageError ("HTTP " <> show status)
 where
  top = T.take 6000 bodyText
  maintenance =
    any
      (`T.isInfixOf` top)
      ["メンテナンス中", "ただいまメンテナンス", "システムメンテナンスのため", "メンテナンスのお知らせ", "サービスを一時停止", "一時停止のお知らせ", "サービス停止のお知らせ", "一時休止して", "休止のお知らせ"]
