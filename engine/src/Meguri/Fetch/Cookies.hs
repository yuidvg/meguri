-- | ログインした状態で読むための Cookie。
--
-- 利用者が、自分のブラウザでログインして書き出した Cookie のファイル（Netscape の cookies.txt の形）を置く。
-- meguri はそれを読むだけで、ログインはしない。パスワードは扱わない。ファイルを書き換えない
-- （応答の Set-Cookie を、次の取得に持ち越さない）。
--
-- Cookie が付くのは、その Cookie のドメインに合うホストへの取得だけ（転送先でも、合うかを見直す）。
-- 値は、ログにも、実行の記録にも、エラーの文にも出さない。
module Meguri.Fetch.Cookies
  ( Cookies (..)
  , noCookies
  , readCookies
  , cookiesFrom
  , parseCookies
  , appliesTo
  , sentTo
  ) where

import Control.Exception (try)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Time (UTCTime, addUTCTime, getCurrentTime)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Network.HTTP.Client (Cookie (..), CookieJar, computeCookieString, createCookieJar, destroyCookieJar, parseRequest)
import Protolude hiding (try)

data Cookies = Cookies
  { -- | Cookie のファイル。curl-impersonate には、ファイルのまま渡す（値を引数に出さない）
    file :: Maybe FilePath
  , -- | http-client に渡す
    jar :: CookieJar
  , -- | Cookie のドメイン（小文字。先頭の点なし）
    domains :: [Text]
  }

noCookies :: Cookies
noCookies = Cookies Nothing (createCookieJar []) []

-- | そのホストへの取得に、Cookie が付くことがあるか（ドメインが同じか、その下のホスト）
appliesTo :: Cookies -> Text -> Bool
appliesTo c host = any (\d -> h == d || ("." <> d) `T.isSuffixOf` h) c.domains
 where
  h = T.toLower host

-- | Cookie のファイルを読む。読めない・使える Cookie が1つも無いなら、その理由（値は入れない）
readCookies :: FilePath -> IO (Either Text Cookies)
readCookies path
  -- curl は、= を含む引数をファイル名でなく Cookie の文字列として読む
  | '=' `elem` path = pure (Left "Cookie のファイルのパスに = は使えない")
  | otherwise = do
      r <- try (TIO.readFile path)
      now <- getCurrentTime
      pure $ case r of
        Left (_ :: IOException) -> Left ("Cookie のファイルを読めない：" <> toS path)
        Right text -> maybe (Left ("Cookie のファイルに、使える Cookie が無い（Netscape の cookies.txt の形でないか、どれも期限切れ）：" <> toS path)) Right (cookiesFrom now (Just path) text)

-- | Cookie のファイルの中身から（純粋）。使える Cookie が1つも無ければ 'Nothing'
cookiesFrom :: UTCTime -> Maybe FilePath -> Text -> Maybe Cookies
cookiesFrom now file text = case parseCookies now text of
  [] -> Nothing
  cs ->
    let jar = createCookieJar cs
     in Just Cookies {file, jar, domains = ordNub [decodeUtf8 c.cookie_domain | c <- destroyCookieJar jar]}

-- | Netscape の cookies.txt：1行に1つ、タブ区切りで
-- 「ドメイン・下のホストにも付けるか・パス・https だけか・期限（秒。0 はブラウザを閉じるまで）・名前・値」。
-- @#HttpOnly_@ で始まる行は、スクリプトから読めない Cookie。ほかの # の行は注記。期限切れは捨てる
parseCookies :: UTCTime -> Text -> [Cookie]
parseCookies now = mapMaybe line . T.lines
 where
  line raw = do
    let (httpOnly, l) = case T.stripPrefix "#HttpOnly_" raw of
          Just rest -> (True, rest)
          Nothing -> (False, raw)
    guard (not ("#" `T.isPrefixOf` l))
    [domain, sub, path, secure, expiry, name, value] <- Just (T.splitOn "\t" (T.dropWhileEnd (== '\r') l))
    secs <- readMaybe (T.unpack expiry) :: Maybe Integer
    let host = T.toLower (T.dropWhile (== '.') (T.strip domain))
        expires = if secs == 0 then addUTCTime (365 * 86400) now else posixSecondsToUTCTime (fromInteger secs)
    guard (not (T.null host) && not (T.null name) && expires > now)
    pure
      Cookie
        { cookie_name = encodeUtf8 name
        , cookie_value = encodeUtf8 value
        , cookie_expiry_time = expires
        , cookie_domain = encodeUtf8 host
        , cookie_path = encodeUtf8 (if T.null path then "/" else path)
        , cookie_creation_time = now
        , cookie_last_access_time = now
        , cookie_persistent = secs /= 0
        , cookie_host_only = T.toUpper sub /= "TRUE"
        , cookie_secure_only = T.toUpper secure == "TRUE"
        , cookie_http_only = httpOnly
        }

-- | そのURLへの取得に付く Cookie ヘッダの中身（http-client が付けるものと同じ計算）。付かなければ 'Nothing'。
-- 決まりを確かめるためのもの。値が入るので、出力やログに使わない
sentTo :: UTCTime -> Cookies -> Text -> Maybe Text
sentTo now c url = do
  req <- parseRequest (toS url)
  let (header, _) = computeCookieString req c.jar now True
  guard (header /= "")
  pure (decodeUtf8 header)
