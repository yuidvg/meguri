module Model exposing (Concluding(..), Filters, Keeping(..), Model, Msg(..), Phase(..), Sort(..), cheapest, coverageKey, defaultFilters, frameKey, frames, isNarrow, pageSize, passes, seenKey, seens, siteOn, visible)

{-| 画面の状態と、そこから決まる値（どの売り物を、どの順で見せるか）。
-}

import Api.Generated as Api exposing (Conclusion, Coverage, Finding, Interpretation, Saved, SavedMeta, Tally)
import Browser
import Browser.Navigation as Nav
import Dict exposing (Dict)
import Format
import Http
import Json.Encode exposing (Value)
import Set exposing (Set)
import Url exposing (Url)


type Phase
    = Idle
      -- 文を計画にしている
    | Reading
      -- 保存した結果（この番号のもの）を開いている
    | Opening String
      -- 販路を当たっている
    | Looking
    | Complete
      -- 利用者が止めた
    | Halted
      -- 途中で失敗した・切れた（そこまでの結果は残す）
    | Broke String


type Sort
    = Cheapest
    | Dearest
      -- ポイントを引いた額の安い順
    | Effective


{-| 結論（どれを買うのがよいか）。検索が終わったら頼む
-}
type Concluding
    = NotAsked
    | Writing
    | Written Conclusion
      -- 書けなかった理由
    | NotWritten String


{-| いま出ている結果を、保存したか
-}
type Keeping
    = NotKept
    | Keeping
    | Kept SavedMeta
      -- 保存できなかった理由
    | KeepFailed String


{-| 絞り込み。外したものを持つ（何も外していないのが既定）
-}
type alias Filters =
    { sitesOff : Set String

    -- 「すべて外す」のあと：ここにある販路だけを出す（あとから届く販路も外れたまま）
    , sitesOnly : Maybe (Set String)
    , framesOff : Set String
    , seensOff : Set String
    , priceMin : String
    , priceMax : String
    }


type alias Model =
    { key : Nav.Key
    , width : Int
    , cloudflare : Bool
    , -- 検索窓の中身
      query : String
    , -- 探している文
      asked : String
    , phase : Phase
    , interpretation : Maybe Interpretation
    , findings : Dict String Finding
    , coverage : Dict String Coverage
    , tally : Maybe Tally
    , conclusion : Concluding
    , keeping : Keeping
    , -- 開いている、保存した結果（いま探したものなら無い）
      opened : Maybe SavedMeta
    , -- 保存した検索の一覧（最初の画面に出す）
      saved : List SavedMeta
    , savedProblem : Maybe String
    , -- 消してよいかを確かめている保存の番号
      forgetting : Maybe String
    , filters : Filters
    , sort : Sort
    , -- 何件まで描くか
      shown : Int
    , filtersOpen : Bool
    , reachOpen : Bool
    , -- 売り物が届いた販路（id）。届いた順
      arrived : List String
    , -- アイコンを読めなかった販路（id）。頭文字で代える
      iconless : Set String
    , -- スマートフィルター（探している物そのものでない出品を外す）をかけるか。次に探すときから効く
      smart : Bool
    }


type Msg
    = UrlRequested Browser.UrlRequest
    | UrlChanged Url
    | Resized Int
    | QueryChanged String
    | SmartToggled Bool
    | Submitted
    | ExampleChosen String
    | GotPlan String (Result Http.Error Interpretation)
    | GotEvents (List Value)
    | IconFailed String
    | StreamClosed (Maybe String)
    | ConclusionAsked
    | GotConclusion String (Result Http.Error Conclusion)
    | SavePressed
    | GotKept String (Result Http.Error SavedMeta)
    | GotSavedList (Result Http.Error (List SavedMeta))
    | GotOpened String (Result Http.Error Saved)
    | SearchAgain
    | ForgetAsked String
    | ForgetCancelled
    | ForgetConfirmed String
    | GotForgotten String (Result Http.Error (List SavedMeta))
    | StopPressed
    | SiteToggled String Bool
    | SitesAll Bool
    | Retried
    | FrameToggled String Bool
    | SeenToggled String Bool
    | PriceMinChanged String
    | PriceMaxChanged String
    | SortChosen Sort
    | MoreShown
    | FiltersOpenToggled
    | ReachToggled


pageSize : Int
pageSize =
    60


isNarrow : Model -> Bool
isNarrow model =
    model.width < 900


{-| 枠（engine の Frame）と、画面での呼び方。並びは、見せる順
-}
frames : List ( Api.Frame, String )
frames =
    [ ( Api.BuyNow, "新品・即決" )
    , ( Api.Secondhand, "中古" )
    , ( Api.Flawed, "訳あり" )
    , ( Api.Bidding, "オークション" )
    , ( Api.Gone, "売り切れ・終了" )
    ]


frameKey : Api.Frame -> String
frameKey f =
    case f of
        Api.BuyNow ->
            "buynow"

        Api.Bidding ->
            "bidding"

        Api.Flawed ->
            "flawed"

        Api.Secondhand ->
            "secondhand"

        Api.Gone ->
            "gone"


{-| 購入ページで確かめたかの3つの組
-}
seens : List ( String, String )
seens =
    [ ( "confirmed", "購入ページで確認済" )
    , ( "partial", "一部だけ確認" )
    , ( "listed", "一覧の値のまま" )
    ]


seenKey : Api.Checking -> String
seenKey c =
    case c of
        Api.Confirmed ->
            "confirmed"

        Api.Partial ->
            "partial"

        Api.NotRead ->
            "listed"

        Api.Waiting ->
            "listed"

        Api.Unread ->
            "listed"


{-| 既定では、入札次第のものと、いまは買えないものを外す
-}
defaultFilters : Filters
defaultFilters =
    { sitesOff = Set.empty
    , sitesOnly = Nothing
    , framesOff = Set.fromList [ frameKey Api.Bidding, frameKey Api.Gone ]
    , seensOff = Set.empty
    , priceMin = ""
    , priceMax = ""
    }


coverageKey : Coverage -> String
coverageKey c =
    String.join "\t"
        [ c.site
        , c.term
        , case c.market of
            Api.New ->
                "new"

            Api.Used ->
                "used"
        ]


{-| その販路を出すか
-}
siteOn : Filters -> String -> Bool
siteOn f site =
    case f.sitesOnly of
        Just only ->
            Set.member site only

        Nothing ->
            not (Set.member site f.sitesOff)


passes : Filters -> Finding -> Bool
passes f x =
    let
        atLeast n =
            Maybe.withDefault False (Maybe.map (\v -> v >= n) x.atLeast)

        atMost n =
            Maybe.withDefault False (Maybe.map (\v -> v <= n) x.atLeast)
    in
    siteOn f x.site
        && not (Set.member (frameKey x.frame) f.framesOff)
        && not (Set.member (seenKey x.checking) f.seensOff)
        && Maybe.withDefault True (Maybe.map atLeast (Format.toAmount f.priceMin))
        && Maybe.withDefault True (Maybe.map atMost (Format.toAmount f.priceMax))


{-| 見せる売り物を、見せる順で。額の分からないものは後ろ
-}
visible : Model -> List Finding
visible model =
    ordered model.sort model


{-| 見せる売り物を、安い順で（結論を頼むときに渡す並び）
-}
cheapest : Model -> List Finding
cheapest model =
    ordered Cheapest model


ordered : Sort -> Model -> List Finding
ordered sort model =
    let
        rank x =
            case ( x.atLeast, sort ) of
                ( Just n, Cheapest ) ->
                    ( 0, n )

                ( Just n, Dearest ) ->
                    ( 0, negate n )

                ( Just n, Effective ) ->
                    ( 0, n - Maybe.withDefault 0 x.points )

                ( Nothing, _ ) ->
                    ( 1, 0 )
    in
    Dict.values model.findings
        |> List.filter (passes model.filters)
        |> List.sortBy (\x -> ( rank x, x.url ))
