{-# LANGUAGE TemplateHaskell #-}

-- | 画面とやりとりする値。サーバの JSON と、Elm の型・デコーダ（servant-elm が作る）は、ここの定義から出る。
--
-- 名前は engine に合わせる（'Finding'・'Coverage'）。engine の値に、engine の言い方（"Meguri.Render"）を
-- 足しただけのもので、画面のための判断はここに置かない。額は円の整数、時刻は engine の文字列のまま。
module Meguri.Web.Types
  ( PlanReq (..)
  , MarketChoice (..)
  , Plan (..)
  , Interpretation (..)
  , Market (..)
  , Frame (..)
  , Checking (..)
  , Finding (..)
  , StatusKind (..)
  , Coverage (..)
  , Excluded (..)
  , Tally (..)
  , Started (..)
  , Changed (..)
  , Failure (..)
  , SearchEvent (..)
  , ConcludeReq (..)
  , Part (..)
  , Conclusion (..)
  , SaveReq (..)
  , SavedMeta (..)
  , Saved (..)
  ) where

import Elm.Derive (defaultOptions, deriveBoth)
import Protolude

-- | 利用者が検索窓に入れた文
newtype PlanReq = PlanReq
  { text :: Text
  }
  deriving stock (Eq, Show)

-- | 新品・中古のどちらを当たるか
data MarketChoice = AnyMarket | NewOnly | UsedOnly
  deriving stock (Eq, Show)

-- | 検索の計画。engine の Request（何を・どこを）のうち、画面から決められる部分。
--
-- URL は持たない（名指しのページは受け付けない。サーバに、渡されたURLを取りに行かせない）。
-- 判定は、スマートフィルター（jev）だけを持つ。外のコマンドは持たない（サーバで、渡されたコマンドを走らせない）。
-- jev は1件ずつ決まる判定なので、一覧が取れた販路から順に結果を出せる。
data Plan = Plan
  { -- | 販路の検索窓に入れる語
    terms :: [Text]
  , market :: MarketChoice
  , -- | この額以上のもの（付属品よけ）
    minPrice :: Maybe Int
  , -- | この額以下のもの
    maxPrice :: Maybe Int
  , -- | 商品名にこの語を含むもの
    has :: [Text]
  , -- | 商品名にこの語を含まないもの
    lacks :: [Text]
  , -- | スマートフィルター：この文で探している物そのものかを、jev に聞いて、違うもの（空箱・付属品・別の機種）を外す。
    -- 文は、利用者が検索窓に入れたもの。'Nothing' なら、かけない
    smart :: Maybe Text
  }
  deriving stock (Eq, Show)

-- | 文を計画にした結果。解釈したモデルの名前か、解釈しなかった理由のどちらかが付く
data Interpretation = Interpretation
  { plan :: Plan
  , -- | 解釈したモデル。解釈しなかった（文をそのまま検索語にした）なら 'Nothing'
    by :: Maybe Text
  , -- | 解釈しなかった理由
    note :: Maybe Text
  }
  deriving stock (Eq, Show)

data Market = New | Used
  deriving stock (Eq, Ord, Show)

-- | 候補を置く枠（engine の Frame と同じ5つ）
data Frame = BuyNow | Bidding | Flawed | Secondhand | Gone
  deriving stock (Eq, Show)

-- | 個別ページ（購入ページ）で確かめたか
data Checking
  = -- | 読まない（一覧の値のまま。読むのは、販路と新品・中古の組ごとに安い順の数件だけ）
    NotRead
  | -- | 読むことにして、まだ読めていない
    Waiting
  | -- | 確認済み
    Confirmed
  | -- | 読めたが、足りない項目がある
    Partial
  | -- | 読めなかった
    Unread
  deriving stock (Eq, Show)

-- | 結果の1件（engine の Finding に、言い方を足したもの）
data Finding = Finding
  { url :: Text
  , site :: Text
  , siteName :: Text
  , -- | 販路の区分（大手モール・リユース店 など）
    category :: Text
  , -- | 販路のアイコン（そのサイトの favicon）。https の、公開のホストのものだけ
    icon :: Maybe Text
  , name :: Maybe Text
  , -- | 画像。https の、公開のホストのものだけ
    image :: Maybe Text
  , -- | 支払額＝税込価格＋送料。どちらかが分からなければ無い
    payable :: Maybe Int
  , priceIncl :: Maybe Int
  , priceExcl :: Maybe Int
  , -- | 少なくとも払う額（支払額、無ければ価格）。並べるときに使う
    atLeast :: Maybe Int
  , -- | 付くポイント。サイトの表示のまま（円に直していない）
    points :: Maybe Int
  , -- | ポイントが、Cookie を付けて取ったページの表示か。False なら、ログインなしの表示（参考）
    pointsSignedIn :: Bool
  , -- | 送料の言い方（「送料無料」「送料は配送先しだい」など）
    shipping :: Text
  , -- | 在庫の言い方
    stock :: Text
  , condition :: Maybe Text
  , seller :: Maybe Text
  , frame :: Frame
  , checking :: Checking
  , -- | 足りない項目（'Partial'）か、読めなかった理由（'Unread'）
    checkingNote :: Maybe Text
  , -- | オークションの入札数と終了時刻
    bids :: Maybe Int
  , endsAt :: Maybe Text
  , -- | 同じ在庫が出ていた別の窓口（URL）
    duplicates :: [Text]
  , notes :: [Text]
  , -- | 値を読んだ時刻（JST）
    at :: Text
  }
  deriving stock (Eq, Show)

-- | 検索1回の状態の種類
data StatusKind
  = -- | まだ終わっていない
    Pending
  | Found
  | Zero
  | Blocked
  | Stopped
  | -- | 取りに行って、ページは取れたが、売り物を読めなかった（HTTP で読めると確かめていない販路）
    Unreadable
  | TimedOut
  | Failed
  | -- | ここから下は、取りに行っていない。買う販路ではない・新品か中古かが合わない
    OutOfScope
  | -- | 検索URLを組み立てられない（入口を自分で開く）
    NeedsBrowser
  | -- | カタログの記録で、どの方法でも読めなかった（検索URLも無い）
    BlockedBefore
  | -- | カタログの記録で、止まっている（検索URLも無い）
    StoppedBefore
  deriving stock (Eq, Show)

-- | どこまで探したかの1行：検索1回（販路・語・新品か中古か）
data Coverage = Coverage
  { site :: Text
  , siteName :: Text
  , category :: Text
  , -- | 販路のアイコン（そのサイトの favicon）
    icon :: Maybe Text
  , term :: Text
  , market :: Market
  , status :: StatusKind
  , -- | 状態の言い方（engine の statusShort）。終わっていなければ空
    statusText :: Text
  , -- | 残した売り物の数
    found :: Int
  , -- | 自分で開くURL（検索URL、ブロックされたページ）
    links :: [Text]
  }
  deriving stock (Eq, Show)

-- | どの条件が、いくつ外したか
data Excluded = Excluded
  { by :: Text
  , count :: Int
  }
  deriving stock (Eq, Show)

-- | 数え上げ
data Tally = Tally
  { -- | 一覧で見かけた数
    sighted :: Int
  , -- | そのうち、探している物と認めた数
    accepted :: Int
  , -- | 一覧の値で、条件が外した数
    excluded :: [Excluded]
  , -- | 個別ページの値で、条件が外した数
    excludedAfterRead :: [Excluded]
  , -- | 個別ページを読むことにした数
    toRead :: Int
  , -- | そのうち、終わった数（読めた・読めなかった）
    readDone :: Int
  }
  deriving stock (Eq, Show)

-- | 検索が始まった：する検索の全部（まだ終わっていない行）
data Started = Started
  { coverage :: [Coverage]
  , -- | カタログの販路の数
    catalog :: Int
  }
  deriving stock (Eq, Show)

-- | 前に送った分からの変化
data Changed = Changed
  { -- | 新しい・変わった売り物（url が同じものを置き換える）
    upsert :: [Finding]
  , -- | 無くなった売り物の url
    remove :: [Text]
  , -- | 変わった行（site・term・market が同じものを置き換える）
    coverage :: [Coverage]
  , tally :: Tally
  }
  deriving stock (Eq, Show)

newtype Failure = Failure
  { message :: Text
  }
  deriving stock (Eq, Show)

-- | /api/search が流すもの。1行に1つ
data SearchEvent
  = EvStarted Started
  | EvChanged Changed
  | -- | 終わった。ここまでの 'EvChanged' を当てたものが、結果の全部
    EvFinished Tally
  | EvFailed Failure
  | -- | つながっていることを知らせるだけ
    EvBeat
  deriving stock (Eq, Show)

-- | 結論を頼むときに渡すもの
data ConcludeReq = ConcludeReq
  { -- | 利用者が入れた文
    asked :: Text
  , plan :: Plan
  , -- | 画面に出ている売り物（安い順に、上から40件まで）
    findings :: [Finding]
  , -- | 画面に出ている売り物の全部の数（絞り込みのあと）
    total :: Int
  }
  deriving stock (Eq, Show)

-- | 結論の文の部品
data Part
  = -- | 文
    Say Text
  | -- | 売り物の指し示し（渡された売り物の url）。画面は、ここにその売り物のカードを出す
    Mention Text
  deriving stock (Eq, Show)

-- | 結論。書いたモデルの名前か、書かなかった理由のどちらかが付く
data Conclusion = Conclusion
  { -- | 段落ごとの、文と指し示しの並び。書かなかったなら空
    paragraphs :: [[Part]]
  , by :: Maybe Text
  , note :: Maybe Text
  }
  deriving stock (Eq, Show)

-- | 保存する検索の結果。画面が、いま持っているものを渡す（サーバは検索の結果を持っていない）
data SaveReq = SaveReq
  { -- | 利用者が入れた文
    asked :: Text
  , interpretation :: Interpretation
  , -- | 売り物の全部（絞り込みの前）
    findings :: [Finding]
  , coverage :: [Coverage]
  , tally :: Maybe Tally
  , -- | 結論。書いていなければ無い
    conclusion :: Maybe Conclusion
  }
  deriving stock (Eq, Show)

-- | 保存したものの見出し
data SavedMeta = SavedMeta
  { -- | 保存した時刻から作った番号（URL の ?saved= に入る）
    id :: Text
  , asked :: Text
  , -- | 保存した時刻（JST）。額と在庫は、この時点のもの
    savedAt :: Text
  , -- | 売り物の数
    count :: Int
  , -- | いちばん安い額
    cheapest :: Maybe Int
  }
  deriving stock (Eq, Show)

-- | 保存したもの
data Saved = Saved
  { meta :: SavedMeta
  , search :: SaveReq
  }
  deriving stock (Eq, Show)

deriveBoth defaultOptions ''PlanReq
deriveBoth defaultOptions ''MarketChoice
deriveBoth defaultOptions ''Plan
deriveBoth defaultOptions ''Interpretation
deriveBoth defaultOptions ''Market
deriveBoth defaultOptions ''Frame
deriveBoth defaultOptions ''Checking
deriveBoth defaultOptions ''Finding
deriveBoth defaultOptions ''StatusKind
deriveBoth defaultOptions ''Coverage
deriveBoth defaultOptions ''Excluded
deriveBoth defaultOptions ''Tally
deriveBoth defaultOptions ''Started
deriveBoth defaultOptions ''Changed
deriveBoth defaultOptions ''Failure
deriveBoth defaultOptions ''SearchEvent
deriveBoth defaultOptions ''ConcludeReq
deriveBoth defaultOptions ''Part
deriveBoth defaultOptions ''Conclusion
deriveBoth defaultOptions ''SaveReq
deriveBoth defaultOptions ''SavedMeta
deriveBoth defaultOptions ''Saved
