-- | Shopify（検索は Storefront GraphQL、個別は JSON-LD）。francfranc・unico・ワンダーレックス。
--
-- 検索のURLは GraphQL の窓口（/api/…/graphql.json）。POST の本文（'PostSpec'）の「{q}」に検索語が
-- 入る（"Meguri.Fetch.Http" の 'searchReq'）。一覧は、HTML ではなく GraphQL の応答から読む。
-- トークンはサイトのJSに書いてある公開のもの（カタログの 'graphqlSearch'）。
module Meguri.Site.Shopify
  ( listX
  , wonderrex
  ) where

import Data.Aeson (Value (..))
import Data.Text qualified as T
import Meguri.Catalog (Channel (..), lookupSite)
import Meguri.Extract.Html (Tags, hasClass, innerText, subtrees)
import Meguri.Extract.JsonLd (arr, at, atPath, decodeLenient, str)
import Meguri.Fetch.Http (hostOf)
import Meguri.Site.Common
import Meguri.Site.Store (cartWhere, compact, visibleText)
import Meguri.Text (clean, percentEncode)
import Meguri.Types
import Protolude

-- | Storefront GraphQL の search の応答（JSON の文字列）→ 候補。
-- 応答に data.search が無い（出力の誤りなど）ときは、0件とは読まずに「1件も抜き出せない」のまま返す。
listX :: ListCtx -> Tags -> Text -> ListOut
listX ctx _ html =
  case decodeLenient html >>= atPath ["data", "search"] of
    Nothing -> ListOut [] False []
    Just search ->
      let nodes = maybe [] arr (at "nodes" search)
          offers = mapMaybe (nodeOffer ctx) nodes
       in ListOut offers (null offers) []

nodeOffer :: ListCtx -> Value -> Maybe (Offer OnList)
nodeOffer ctx node = do
  title <- str =<< at "title" node
  handle <- str =<< at "handle" node
  let var = head (maybe [] arr (at "nodes" =<< at "variants" node))
      url = "https://" <> hostOf ctx.pageUrl <> "/products/" <> percentEncode (encodeUtf8 handle)
      priceIncl = case var of
        Nothing -> missing SearchList "variants が空で、一覧に価格が無い（個別ページで読む）"
        Just v -> case at "amount" =<< at "price" v of
          Nothing -> missing SearchList "最初の variant に価格が無い"
          Just a -> case (amountYen a, str =<< at "currencyCode" =<< at "price" v) of
            (Just (raw, y), Just "JPY") -> withNote "Storefront の variant の価格（税込として読む）" (gotRaw SearchList raw y)
            (_, Just other) -> withNote ("通貨が " <> other <> "（円に換算しない）") (missing SearchList "円の価格が読めなかった")
            _ -> missing SearchList "最初の variant に価格が無い"
      stock = case var of
        Nothing -> missing SearchList "一覧に在庫の表示なし"
        Just v -> case at "availableForSale" v of
          Just (Bool True) -> gotRaw SearchList "availableForSale" InStock
          Just (Bool False) -> gotRaw SearchList "availableForSale" OutOfStock
          _ -> missing SearchList "一覧に在庫の表示なし"
  pure
    (listOffer ctx url)
      { name = slMaybe "商品名が読めなかった" (Just title)
      , priceIncl
      , priceExcl = missing SearchList "一覧は税込の表示（Storefront の価格）"
      , stock
      , seller = slMaybe "一覧に販売者の表示なし" ((.label) <$> lookupSite ctx.siteId)
      , image = slMaybe "画像なし" (str =<< at "url" =<< at "featuredImage" node)
      , keys = noKeys {siteItemId = Just handle}
      }

-- | 価格の amount。GraphQL では文字列で返る（"9990.0"）ので、小数を四捨五入して読む
amountYen :: Value -> Maybe (Text, Yen)
amountYen v = case v of
  String t | Just n <- amountOf t -> Just (t, Yen (round n))
  _ -> Nothing
 where
  -- 数字と点だけの最初のまとまり（"9990.0"）を、小数として読む
  amountOf t = readMaybe (T.takeWhile (`elem` ("0123456789." :: [Char])) t) :: Maybe Double

-- | ワンダーレックスの個別ページ。
-- JSON-LD の価格は、日本の Shopify の決まりとして税込と読む。状態ランクは本文の商品説明の表
-- （「状態ランク」の行の「Aランク/…」まで）。SKU は EAN でないことが多いので、品番のままにする。
wonderrex :: Adapter
wonderrex = Adapter (Just listX) (Just (\ctx d -> wonderrexItem ctx (visibleText ctx.tags) d))

wonderrexItem :: ItemCtx -> Text -> Draft -> Draft
wonderrexItem ctx body d =
  d
    { priceIncl = case d.priceIncl.value of
        Just _ -> withNote "JSON-LD の価格。日本の Shopify の価格は税込として読む（2026-11-26 に確かめた）" d.priceIncl
        Nothing -> missing JsonLd "価格が読めない"
    , buy = case cartWhere "カートに入れる" (hasClass "product-form__add-button") ctx.tags of
        Just b -> got Body b
        Nothing -> missing Body "カートのボタンが見つからない"
    , condition = bodyField Body "状態ランクの表示なし" (rankLine ctx.tags) `orField` d.condition
    , seller = d.seller `orField` withNote "直販（販売者は店そのもの）" (got Body "ワンダーレックス")
    , shipping = missing Body "個別ページに送料の表示なし（/policies/shipping-policy で確かめる）"
    }

-- | 商品説明の表（div.rte）の中の「状態ランク」の直後から、次の欄（「付属品」）の手前まで。
-- 本文には「状態ランク別から探す」のナビも並ぶので、表の中だけで探す
rankLine :: Tags -> Maybe Text
rankLine ts =
  listToMaybe
    [ clean 40 (T.takeWhile (/= '付') (T.drop (T.length "状態ランク") hit))
    | el <- subtrees (hasClass "rte") ts
    , let c = compact (innerText el)
    , let hit = snd (T.breakOn "状態ランク" c)
    , not (T.null hit)
    ]