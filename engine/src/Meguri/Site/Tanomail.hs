-- | たのめーる。一覧はカード（result-items_detail）で、2通りある。
--
-- * 1つの商品のカード：題・「提供価格 2,200円（税込）」・「在庫状況：在庫あります」・品番を持つ。
-- * バリエーションのカード：題と「1,909円～（税込）」（いちばん安いものの額）だけを持ち、その下の表（variation-table）に、
--   申込番号ごとの行（品番・規格・入数・提供価格）が並ぶ。売り物は行のほうなので、行を1件ずつ読む。表には在庫が出ない。
--   表に出るのは5行まで（残りは「すべてのバリエーションを見る」の先）。
--
-- 0件のページは「（検索語）に該当する商品はございませんでした。」。
module Meguri.Site.Tanomail (adapter) where

import Data.Text qualified as T
import Meguri.Extract.Html
import Meguri.Extract.Price (parseYen)
import Meguri.Site.Common
import Meguri.Site.Store (stockFromWords, visibleTexts)
import Meguri.Text (squish)
import Meguri.Types
import Protolude
import Text.HTML.TagSoup (Tag)

adapter :: Adapter
adapter = Adapter (Just listPage) Nothing

listPage :: ListCtx -> Tags -> Text -> ListOut
listPage ctx ts html =
  ListOut
    { offers = concatMap card (subtrees (hasClass "result-items_detail") ts)
    , zero = "に該当する商品はございませんでした" `T.isInfixOf` html
    , follow = []
    }
 where
  card el = fromMaybe [] $ do
    h2 <- head (subtrees (isEl "h2") el)
    href <- attr "href" =<< find (isJust . attr "href") h2
    let url = stripQuery (absUrl ctx.pageUrl href)
        title = mfilter (not . T.null) (Just (squish (innerText h2)))
        image = slMaybe "画像なし" (absUrl ctx.pageUrl <$> (attr "src" =<< find (isJust . attr "src") el))
        base =
          (listOffer ctx url)
            { name = slMaybe "商品名が読めなかった" title
            , seller = withNote "直販（販売者は店そのもの）" (sl "たのめーる")
            , image = image
            }
        texts = visibleTexts el
        after label = head [T.strip v | t <- texts, Just v <- [T.stripPrefix label t], not (T.null (T.strip v))]
        next label = head [v | (t, v) <- zip texts (drop 1 texts), label `T.isPrefixOf` t]
        rows = mapMaybe (row base title) (concatMap (subtrees (isEl "tr")) (subtrees (hasClass "variation-table") el))
    pure $
      if "/product/variation/" `T.isInfixOf` url
        then
          if null rows
            then
              [ base
                  { priceIncl = (missing SearchList "バリエーションのカードで、額は「いちばん安いものの額～」。どの品の額かは一覧では決まらない") {raw = textOfClass "detail-desc_price--price" el}
                  , stock = missing SearchList "一覧に在庫の表示なし"
                  }
              ]
            else rows
        else
          [ base
              { priceIncl = price (textOfClass "detail-desc_price--price" el)
              , stock = case next "在庫状況" of
                  Just s | Just v <- stockFromWords s -> gotRaw SearchList s v
                  Just s -> (missing SearchList "在庫の表示を解釈できなかった") {raw = Just s}
                  Nothing -> missing SearchList "一覧に在庫の表示なし"
              , keys = noKeys {model = after "品番／型番：", siteItemId = itemId url}
              }
          ]

  -- バリエーションの表の1行。申込番号のリンクを持つ行だけが売り物
  row base title tr = do
    let cells = subtrees (isEl "td") tr
        linked = break (any (\t -> maybe False ("/product/" `T.isInfixOf`) (attr "href" t))) cells
    (linkCell, rest) <- case linked of
      (_, c : cs) -> Just (c, cs)
      _ -> Nothing
    href <- attr "href" =<< find (isJust . attr "href") linkCell
    let url = stripQuery (absUrl ctx.pageUrl href)
        cellText = squish . innerText
        (specs, priced) = break (T.isInfixOf "（税込）" . cellText) rest
        specTexts = filter (not . T.null) (map cellText specs)
    pure
      base
        { url = url
        , name = slMaybe "商品名が読めなかった" ((\t -> T.unwords (t : specTexts)) <$> title)
        , priceIncl = price (cellText <$> head priced)
        , stock = missing SearchList "一覧（バリエーションの表）に在庫の表示なし"
        , keys = noKeys {model = head specTexts, siteItemId = itemId url}
        }

  -- 「提供価格 2,200円（税込） 2,000円（税抜）」。「（税込）」の前の額を読む
  price = \case
    Nothing -> missing SearchList "価格が読めなかった"
    Just t -> case T.breakOn "（税込）" t of
      (before, found') | not (T.null found'), Just y <- parseYen (T.replace "提供価格" "" before) -> (sl y) {raw = Just t}
      _ -> (missing SearchList "価格の欄に「（税込）」の額が無い") {raw = Just t}

  itemId url = find (T.all isDigit) (filter (not . T.null) (drop 1 (T.splitOn "/product/" url) >>= T.splitOn "/"))

isEl :: Text -> Tag Text -> Bool
isEl n t = (fst <$> tagOpenParts t) == Just n
