-- | 文を、検索の計画にする（'Interpret' の本番のインタプリタ）と、engine で探す（'Engine' の本番のインタプリタ）。
--
-- web が LLM を呼ぶのは、この文の解釈と、結論（"Meguri.Web.Conclude"）の2か所
-- （OpenRouter の chat completions。解釈の出力は JSON Schema で縛る）。
-- engine は LLM を呼ばない。検索の結果は、計画（'Plan'）と、そのときのサイトの中身だけで決まる。
--
-- * キー（@OPENROUTER_API_KEY@）が無い、時間内に返らない、返った JSON が計画として読めない、のどれでも、
--   文をそのまま検索語にした計画を返し、解釈しなかった理由を付ける（検索は止めない）。
-- * 解釈のために送るのは、利用者が入れた文だけ。キーはログに入れない。
module Meguri.Web.Interpret
  ( Interpreter (..)
  , newInterpreter
  , defaultModel
  , runInterpret
  , runEngine
  , chatRequest
  , chatAnswer
  , chatContent
  , httpProblem
  , modelParams
  , capped
  ) where

import Control.Exception (try)
import Data.Aeson (Value, decodeStrict', eitherDecodeStrict', encode, object, withObject, (.!=), (.:), (.:?), (.=))
import Data.Aeson.Types (Pair, Parser, parseEither, parseFail)
import Data.ByteString.Lazy qualified as BL
import Data.Text qualified as T
import Meguri.Fetch.Http (Fetcher)
import Meguri.Judge (JevClient, asker)
import Meguri.Search qualified as Search
import Meguri.Ship (Pref)
import Meguri.Web.Effects
import Meguri.Web.Plan (checked, literal, toRequest)
import Meguri.Web.Prompt (planSchema, systemPrompt)
import Meguri.Web.Types
import Network.HTTP.Client qualified as H
import Network.HTTP.Client.TLS (newTlsManager)
import Network.HTTP.Types.Status (statusCode)
import Polysemy
import Protolude hiding (try)
import System.Timeout (timeout)

data Interpreter = Interpreter
  { -- | OpenRouter のキー。無ければ、解釈しない
    key :: Maybe Text
  , model :: Text
  , manager :: H.Manager
  , -- | 解釈を待つ時間の上限（秒）。過ぎたら、文をそのまま検索語にする
    within :: Int
  }

-- | 既定のモデル。選んだ理由と比べた結果は docs/web.md
defaultModel :: Text
defaultModel = "openai/gpt-6-luna"

-- | キーとモデルの名前から作る。接続は使い回す
newInterpreter :: Maybe Text -> Maybe Text -> IO Interpreter
newInterpreter key model = do
  manager <- newTlsManager
  pure Interpreter {key = mfilter (not . T.null) key, model = fromMaybe defaultModel (mfilter (not . T.null) model), manager, within = 6}

runInterpret :: Member (Embed IO) r => Interpreter -> Sem (Interpret ': r) a -> Sem r a
runInterpret i = interpret $ \case
  InterpretText text -> embed (interpretIO i text)

-- | engine で探す。判定は、計画のスマートフィルター（jev）だけ。jev の道具が無ければ（キーが無い）、
-- スマートフィルターつきの計画は、engine が「キーが無い」と断る（'interpretIO' は、キーが無いときはスマートフィルターを付けない）
runEngine :: Member (Embed IO) r => Maybe JevClient -> Fetcher -> Maybe Pref -> Sem (Engine ': r) a -> Sem r a
runEngine jev fetcher pref = interpret $ \case
  RunSearch plan sink -> embed (Search.searchWith sink (asker jev) fetcher pref (toRequest plan))

interpretIO :: Interpreter -> Text -> IO Interpretation
interpretIO i text = case i.key of
  Nothing -> pure (Interpretation {plan = literal text, by = Nothing, note = Just "OPENROUTER_API_KEY が無いので、文をそのまま検索語にした。スマートフィルターもかけない"})
  Just key -> do
    r <- timeout (i.within * 1000000) (try (H.httpLbs (httpRequest key) i.manager))
    pure $ case r of
      Nothing -> asIs ("解釈が" <> show i.within <> "秒で返らなかったので、文をそのまま検索語にした")
      Just (Left (e :: H.HttpException)) -> asIs ("解釈を頼めなかったので、文をそのまま検索語にした（" <> httpProblem e <> "）")
      Just (Right resp)
        | statusCode (H.responseStatus resp) /= 200 ->
            asIs ("解釈を頼めなかったので、文をそのまま検索語にした（HTTP " <> show (statusCode (H.responseStatus resp)) <> "）")
        | otherwise -> case chatAnswer (BL.toStrict (H.responseBody resp)) >>= checked . capped of
            Right plan -> Interpretation {plan = smartly plan, by = Just i.model, note = Nothing}
            Left why -> asIs ("解釈の答えを計画として読めなかったので、文をそのまま検索語にした（" <> why <> "）")
 where
  -- キーがあるときは、スマートフィルターを付ける（既定。画面で切れる）。照らす文は、利用者が入れた文
  smartly :: Plan -> Plan
  smartly p = Plan {terms = p.terms, market = p.market, minPrice = p.minPrice, maxPrice = p.maxPrice, has = p.has, lacks = p.lacks, smart = Just text}
  asIs why = Interpretation {plan = smartly (literal text), by = Nothing, note = Just why}
  httpRequest key =
    (H.parseRequest_ "https://openrouter.ai/api/v1/chat/completions")
      { H.method = "POST"
      , H.requestHeaders = [("Authorization", "Bearer " <> encodeUtf8 key), ("Content-Type", "application/json")]
      , H.requestBody = H.RequestBodyLBS (encode (chatRequest i.model text))
      , H.responseTimeout = H.responseTimeoutMicro (i.within * 1000000)
      }

-- | OpenRouter に送る本文（純粋）。答えは 'planSchema' の形の JSON だけ
chatRequest :: Text -> Text -> Value
chatRequest model text =
  object $
    [ "model" .= model
    , "messages"
        .= [ object ["role" .= ("system" :: Text), "content" .= systemPrompt]
           , object ["role" .= ("user" :: Text), "content" .= T.take 300 text]
           ]
    , "max_tokens" .= (400 :: Int)
    , "response_format"
        .= object
          [ "type" .= ("json_schema" :: Text)
          , "json_schema" .= object ["name" .= ("plan" :: Text), "strict" .= True, "schema" .= planSchema]
          ]
    , "provider" .= object ["require_parameters" .= True]
    ]
      <> modelParams model

-- | モデルごとに付ける項目。考える過程（reasoning）を切る。切らないと、遅くなるうえ、
-- 考える過程だけで max_tokens を使い切って本文が空になるモデルがある。切り方はモデルで違う（測って確かめた）
modelParams :: Text -> [Pair]
modelParams model
  | "openai/" `T.isPrefixOf` model = [reasoning (object ["effort" .= ("none" :: Text)])]
  | "anthropic/claude-haiku" `T.isPrefixOf` model = [reasoning off]
  | "anthropic/" `T.isPrefixOf` model = [reasoning minimal]
  | any (`T.isPrefixOf` model) ["google/", "z-ai/"] = [reasoning minimal, temperature]
  | otherwise = [reasoning off, temperature]
 where
  reasoning :: Value -> Pair
  reasoning v = "reasoning" .= v
  off = object ["enabled" .= False]
  minimal = object ["effort" .= ("minimal" :: Text)]
  temperature = "temperature" .= (0 :: Int)

-- | モデルの答えを、指示した個数に切る（検索語2・含む語2・含まない語3）。多く返すモデルがある
capped :: Plan -> Plan
capped p = Plan {terms = take 2 p.terms, market = p.market, minPrice = p.minPrice, maxPrice = p.maxPrice, has = take 2 p.has, lacks = take 3 p.lacks, smart = p.smart}

-- | 応答から、モデルの答えの本文を取り出す（純粋）
chatContent :: ByteString -> Either Text Text
chatContent body = first toS $ do
  v <- eitherDecodeStrict' body
  parseEither (withObject "response" (\o -> o .: "choices" >>= firstChoice)) v
 where
  firstChoice :: [Value] -> Parser Text
  firstChoice = \case
    c : _ -> withObject "choice" (\o -> o .: "message" >>= withObject "message" (.: "content")) c
    [] -> parseFail "choices が空"

-- | 応答から、計画を読む（純粋）
chatAnswer :: ByteString -> Either Text Plan
chatAnswer body = do
  content <- chatContent body
  first toS $ do
    inner <- maybe (Left "content が JSON ではない") Right (decodeStrict' (encodeUtf8 (unfence content)))
    parseEither plan inner
 where
  -- ```json … ``` で包んで返すモデルがある
  unfence t =
    let s = T.strip t
     in if "```" `T.isPrefixOf` s then T.strip (T.dropWhileEnd (== '`') (T.drop 1 (T.dropWhile (/= '\n') s))) else s
  plan = withObject "plan" $ \o -> do
    terms <- o .: "terms"
    m <- o .:? "market" .!= ("any" :: Text)
    market <- case m of
      "new" -> pure NewOnly
      "used" -> pure UsedOnly
      "any" -> pure AnyMarket
      other -> parseFail (toS ("market が new・used・any のどれでもない：" <> other))
    minPrice <- o .:? "min_price"
    maxPrice <- o .:? "max_price"
    has <- o .:? "has" .!= []
    lacks <- o .:? "lacks" .!= []
    -- スマートフィルターは、モデルの答えからは決めない（'interpretIO' が付ける）
    pure Plan {terms, market, minPrice, maxPrice, has, lacks, smart = Nothing}

-- | 通信の失敗の言い方。要求の中身（'H.HttpExceptionRequest' の1番目。ヘッダを含む）は出さず、理由だけを出す
httpProblem :: H.HttpException -> Text
httpProblem = \case
  H.HttpExceptionRequest _ why -> T.take 120 (show why)
  H.InvalidUrlException _ why -> "URLの形が正しくない：" <> T.take 80 (toS why)
