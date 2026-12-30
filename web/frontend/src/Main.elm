module Main exposing (main)

{-| meguri の画面。文を入れると、計画にして（/api/plan）、全販路を当たり（/api/search の流れ）、
届いた売り物を同じ形のカードで並べる。
-}

import Api.Generated as Api exposing (Interpretation, Plan)
import Browser
import Browser.Events
import Browser.Navigation as Nav
import Dict
import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Element.Input as Input
import Element.Keyed as Keyed
import Element.Lazy as Lazy
import Element.Region as Region
import Format
import Html.Events
import Http
import Json.Decode as Decode
import Model exposing (Concluding(..), Keeping(..), Model, Msg(..), Phase(..), Sort(..))
import Ports
import Set
import UI.Button as Button exposing (quiet, quietStyle)
import UI.Icon as Icon
import UI.Theme as Theme
import Url exposing (Url)
import Url.Parser
import Url.Parser.Query
import View.Card as Card
import View.Conclusion as Conclusion
import View.Filters as Filters
import View.Journey as Journey
import View.Reach as Reach
import View.Saved as Saved


main : Program { width : Int, height : Int, cloudflare : Bool } Model Msg
main =
    Browser.application
        { init = init
        , view = \model -> { title = title model, body = [ layoutWith { options = [ focusStyle focus ] } [ Theme.family, Font.size Theme.size.md, Font.color Theme.ink, Background.color Theme.surface ] (view model) ] }
        , update = update
        , subscriptions = subscriptions
        , onUrlChange = UrlChanged
        , onUrlRequest = UrlRequested
        }


{-| フォーカスの枠は、ブラウザの側（site.css の :focus-visible）で出す。キーボードで動かしたときだけ出る
-}
focus : FocusStyle
focus =
    { borderColor = Nothing, backgroundColor = Nothing, shadow = Nothing }


title : Model -> String
title model =
    if model.asked == "" then
        "meguri"

    else if model.opened /= Nothing then
        model.asked ++ "（保存） - meguri"

    else
        model.asked ++ " - meguri"



-- 状態


init : { width : Int, height : Int, cloudflare : Bool } -> Url -> Nav.Key -> ( Model, Cmd Msg )
init flags url key =
    let
        model =
            { key = key
            , width = flags.width
            , cloudflare = flags.cloudflare
            , query = ""
            , asked = ""
            , phase = Idle
            , interpretation = Nothing
            , findings = Dict.empty
            , coverage = Dict.empty
            , tally = Nothing
            , conclusion = NotAsked
            , keeping = NotKept
            , opened = Nothing
            , saved = []
            , savedProblem = Nothing
            , forgetting = Nothing
            , filters = Model.defaultFilters
            , sort = Cheapest
            , shown = Model.pageSize
            , filtersOpen = False
            , reachOpen = False
            , arrived = []
            , iconless = Set.empty
            , smart = True
            }
    in
    case route url of
        Asked q ->
            start q model

        Opened id ->
            open id model

        Home ->
            ( model, Api.getApiSaved GotSavedList )


{-| URL が指すもの：?q= の文で探す、?saved= の保存した結果を開く、どちらでもない（最初の画面）
-}
type Route
    = Home
    | Asked String
    | Opened String


route : Url -> Route
route url =
    let
        param name =
            Url.Parser.parse (Url.Parser.query (Url.Parser.Query.string name)) { url | path = "" }
                |> Maybe.andThen identity
                |> Maybe.map String.trim
                |> Maybe.andThen
                    (\v ->
                        if v == "" then
                            Nothing

                        else
                            Just v
                    )
    in
    case ( param "q", param "saved" ) of
        ( Just q, _ ) ->
            Asked q

        ( Nothing, Just id ) ->
            Opened id

        ( Nothing, Nothing ) ->
            Home


{-| 何も出していない状態に戻す（別の検索・保存した結果・最初の画面へ移るとき）
-}
cleared : Model -> Model
cleared model =
    { model
        | query = ""
        , asked = ""
        , phase = Idle
        , interpretation = Nothing
        , findings = Dict.empty
        , coverage = Dict.empty
        , tally = Nothing
        , conclusion = NotAsked
        , keeping = NotKept
        , opened = Nothing
        , forgetting = Nothing
        , filters = Model.defaultFilters
        , shown = Model.pageSize
        , reachOpen = False
        , arrived = []
    }


{-| 保存した結果を開く。探しているものは止める
-}
open : String -> Model -> ( Model, Cmd Msg )
open id model =
    let
        blank =
            cleared model
    in
    ( { blank | phase = Opening id }
    , Cmd.batch [ Ports.searchCancel (), Api.getApiSavedById id (GotOpened id) ]
    )


{-| 文を計画にするところから、探し始める。前の検索は止める
-}
start : String -> Model -> ( Model, Cmd Msg )
start q model =
    let
        blank =
            cleared model
    in
    ( { blank | query = q, asked = q, phase = Reading }
    , Cmd.batch [ Ports.searchCancel (), Api.postApiPlan q (GotPlan q) ]
    )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        filters =
            model.filters

        toggled key on set =
            if on then
                Set.remove key set

            else
                Set.insert key set

        refiltered f =
            ( { model | filters = f, shown = Model.pageSize }, Cmd.none )
    in
    case msg of
        UrlRequested (Browser.Internal url) ->
            ( model, Nav.pushUrl model.key (Url.toString url) )

        UrlRequested (Browser.External href) ->
            ( model, Nav.load href )

        UrlChanged url ->
            case route url of
                Asked q ->
                    if q == model.asked && model.opened == Nothing then
                        ( model, Cmd.none )

                    else
                        start q model

                Opened id ->
                    if Maybe.map .id model.opened == Just id || model.phase == Opening id then
                        ( model, Cmd.none )

                    else
                        open id model

                Home ->
                    ( cleared model, Cmd.batch [ Ports.searchCancel (), Api.getApiSaved GotSavedList ] )

        Resized w ->
            ( { model | width = w }, Cmd.none )

        QueryChanged q ->
            ( { model | query = q }, Cmd.none )

        SmartToggled on ->
            ( { model | smart = on }, Cmd.none )

        Submitted ->
            submit (String.trim model.query) model

        ExampleChosen q ->
            submit q model

        GotPlan q result ->
            if q /= model.asked || model.phase /= Reading then
                ( model, Cmd.none )

            else
                case result of
                    Ok got ->
                        let
                            plan =
                                got.plan

                            -- スマートフィルターを切っているなら、計画から外して探す
                            i =
                                if model.smart then
                                    got

                                else
                                    { got | plan = { plan | smart = Nothing } }
                        in
                        ( { model | interpretation = Just i, phase = Looking }, Ports.searchStart (Api.jsonEncPlan i.plan) )

                    Err e ->
                        ( { model | phase = Broke ("文を計画にできなかった（" ++ httpProblem e ++ "）。") }, Cmd.none )

        GotEvents values ->
            if model.phase /= Looking then
                ( model, Cmd.none )

            else
                let
                    next =
                        List.foldl event model (List.filterMap (Result.toMaybe << Decode.decodeValue Api.jsonDecSearchEvent) values)
                in
                if next.phase == Complete then
                    -- 探し終えたら、結論を頼む
                    conclude next

                else
                    ( next, Cmd.none )

        ConclusionAsked ->
            conclude model

        GotConclusion q result ->
            if q /= model.asked || model.conclusion /= Writing then
                ( model, Cmd.none )

            else
                ( { model
                    | conclusion =
                        case result of
                            Ok c ->
                                if List.isEmpty c.paragraphs then
                                    NotWritten (Maybe.withDefault "結論の答えが空だった" c.note)

                                else
                                    Written c

                            Err e ->
                                NotWritten ("結論を頼めなかった（" ++ httpProblem e ++ "）")
                  }
                , Cmd.none
                )

        StreamClosed problem ->
            if model.phase /= Looking then
                ( model, Cmd.none )

            else
                ( { model
                    | phase =
                        Broke
                            (case problem of
                                Just p ->
                                    "検索が止まった（" ++ p ++ "）。"

                                Nothing ->
                                    "検索の途中で、サーバとの接続が切れた。ここまでに届いた分を出している。"
                            )
                  }
                , Cmd.none
                )

        SavePressed ->
            case model.interpretation of
                Just i ->
                    ( { model | keeping = Keeping }
                    , Api.postApiSaved
                        { asked = model.asked
                        , interpretation = i
                        , findings = Dict.values model.findings
                        , coverage = Dict.values model.coverage
                        , tally = model.tally
                        , conclusion =
                            case model.conclusion of
                                Written c ->
                                    Just c

                                _ ->
                                    Nothing
                        }
                        (GotKept model.asked)
                    )

                Nothing ->
                    ( model, Cmd.none )

        GotKept q result ->
            if q /= model.asked || model.keeping /= Keeping then
                ( model, Cmd.none )

            else
                case result of
                    Ok m ->
                        ( { model | keeping = Kept m, saved = m :: model.saved }, Cmd.none )

                    Err e ->
                        ( { model | keeping = KeepFailed ("保存できなかった（" ++ httpProblem e ++ "）") }, Cmd.none )

        GotSavedList result ->
            case result of
                Ok list ->
                    ( { model | saved = list, savedProblem = Nothing }, Cmd.none )

                Err e ->
                    ( { model | savedProblem = Just ("保存した検索の一覧を読めなかった（" ++ httpProblem e ++ "）") }, Cmd.none )

        GotOpened id result ->
            if model.phase /= Opening id then
                ( model, Cmd.none )

            else
                case result of
                    Ok s ->
                        ( { model
                            | query = s.search.asked
                            , asked = s.search.asked
                            , phase = Complete
                            , interpretation = Just s.search.interpretation
                            , findings = Dict.fromList (List.map (\x -> ( x.url, x )) s.search.findings)
                            , coverage = Dict.fromList (List.map (\c -> ( Model.coverageKey c, c )) s.search.coverage)
                            , tally = s.search.tally
                            , conclusion = Maybe.withDefault NotAsked (Maybe.map Written s.search.conclusion)
                            , keeping = Kept s.meta
                            , opened = Just s.meta
                          }
                        , Cmd.none
                        )

                    Err e ->
                        ( { model | phase = Broke ("保存した結果を開けなかった（" ++ httpProblem e ++ "）。消したか、番号が違う。") }, Cmd.none )

        SearchAgain ->
            if model.asked == "" then
                ( model, Cmd.none )

            else
                -- URL を ?q= に移す。そこから探し始める（UrlChanged）
                ( model, Nav.pushUrl model.key ("/?q=" ++ Url.percentEncode model.asked) )

        ForgetAsked id ->
            ( { model | forgetting = Just id }, Cmd.none )

        ForgetCancelled ->
            ( { model | forgetting = Nothing }, Cmd.none )

        ForgetConfirmed id ->
            ( model, Api.deleteApiSavedById id (GotForgotten id) )

        GotForgotten id result ->
            case result of
                Ok list ->
                    let
                        next =
                            { model
                                | saved = list
                                , savedProblem = Nothing
                                , forgetting = Nothing
                                , keeping =
                                    if model.keeping == Keeping then
                                        Keeping

                                    else if Maybe.map .id (kept model) == Just id then
                                        NotKept

                                    else
                                        model.keeping
                            }
                    in
                    if Maybe.map .id model.opened == Just id then
                        -- 開いていたものを消した：最初の画面へ
                        ( next, Nav.pushUrl model.key "/" )

                    else
                        ( next, Cmd.none )

                Err e ->
                    ( { model | forgetting = Nothing, savedProblem = Just ("消せなかった（" ++ httpProblem e ++ "）") }, Cmd.none )

        IconFailed site ->
            ( { model | iconless = Set.insert site model.iconless }, Cmd.none )

        StopPressed ->
            ( { model | phase = Halted }, Ports.searchCancel () )

        SiteToggled site on ->
            case filters.sitesOnly of
                Just only ->
                    refiltered
                        { filters
                            | sitesOnly =
                                Just
                                    (if on then
                                        Set.insert site only

                                     else
                                        Set.remove site only
                                    )
                        }

                Nothing ->
                    refiltered { filters | sitesOff = toggled site on filters.sitesOff }

        SitesAll on ->
            refiltered
                { filters
                    | sitesOff = Set.empty
                    , sitesOnly =
                        if on then
                            Nothing

                        else
                            Just Set.empty
                }

        Retried ->
            if model.asked == "" then
                ( model, Cmd.none )

            else
                start model.asked model

        FrameToggled key on ->
            refiltered { filters | framesOff = toggled key on filters.framesOff }

        SeenToggled key on ->
            refiltered { filters | seensOff = toggled key on filters.seensOff }

        PriceMinChanged s ->
            refiltered { filters | priceMin = s }

        PriceMaxChanged s ->
            refiltered { filters | priceMax = s }

        SortChosen s ->
            ( { model | sort = s, shown = Model.pageSize }, Cmd.none )

        MoreShown ->
            ( { model | shown = model.shown + Model.pageSize }, Cmd.none )

        FiltersOpenToggled ->
            ( { model | filtersOpen = not model.filtersOpen }, Cmd.none )

        ReachToggled ->
            ( { model | reachOpen = not model.reachOpen }, Cmd.none )


kept : Model -> Maybe Api.SavedMeta
kept model =
    case model.keeping of
        Kept m ->
            Just m

        _ ->
            Nothing


{-| いま見せている売り物（絞り込みのあと。安い順に40件まで）から、結論を頼む
-}
conclude : Model -> ( Model, Cmd Msg )
conclude model =
    case ( model.interpretation, List.take 40 (Model.cheapest model) ) of
        ( Just i, first :: rest ) ->
            ( { model | conclusion = Writing }
            , Api.postApiConclude { asked = model.asked, plan = i.plan, findings = first :: rest, total = List.length (Model.cheapest model) } (GotConclusion model.asked)
            )

        _ ->
            if Dict.isEmpty model.findings then
                ( { model | conclusion = NotAsked }, Cmd.none )

            else
                -- 売り物はあるのに、絞り込みで1件も出ていない
                ( { model | conclusion = NotWritten "いまの絞り込みに合う売り物が無いので、結論を書けない。絞り込みを変えてから頼む。" }, Cmd.none )


submit : String -> Model -> ( Model, Cmd Msg )
submit q model =
    if q == "" then
        ( model, Cmd.none )

    else if String.length q > 300 then
        -- サーバの上限（Meguri.Web.Server の plan）と同じ
        let
            blank =
                cleared model
        in
        ( { blank | query = q, phase = Broke "文が長すぎる（300字まで）。" }, Ports.searchCancel () )

    else
        let
            ( next, cmd ) =
                start q model
        in
        if q == model.asked && model.opened == Nothing then
            -- 同じ文の探し直しは、履歴を重ねない
            ( next, cmd )

        else
            ( next, Cmd.batch [ Nav.pushUrl model.key ("/?q=" ++ Url.percentEncode q), cmd ] )


{-| 流れてきた1行を当てる
-}
event : Api.SearchEvent -> Model -> Model
event ev model =
    let
        covered rows =
            List.foldl (\c -> Dict.insert (Model.coverageKey c) c) model.coverage rows
    in
    case ev of
        Api.EvStarted s ->
            { model | coverage = covered s.coverage }

        Api.EvChanged c ->
            { model
                | findings =
                    List.foldl (\x -> Dict.insert x.url x) (List.foldl Dict.remove model.findings c.remove) c.upsert
                , coverage = covered c.coverage
                , tally = Just c.tally
                , arrived =
                    List.foldl
                        (\x seen ->
                            if List.member x.site seen then
                                seen

                            else
                                seen ++ [ x.site ]
                        )
                        model.arrived
                        c.upsert
            }

        Api.EvFinished t ->
            { model | tally = Just t, phase = Complete }

        Api.EvFailed why ->
            { model | phase = Broke ("検索が失敗した（" ++ why ++ "）。") }

        Api.EvBeat ->
            model


httpProblem : Http.Error -> String
httpProblem e =
    case e of
        Http.BadUrl _ ->
            "URLが正しくない"

        Http.Timeout ->
            "時間内に返らなかった"

        Http.NetworkError ->
            "サーバにつながらない"

        Http.BadStatus code ->
            "HTTP " ++ String.fromInt code

        Http.BadBody _ ->
            "答えを読めなかった"


subscriptions : Model -> Sub Msg
subscriptions _ =
    Sub.batch
        [ Browser.Events.onResize (\w _ -> Resized w)
        , Ports.searchEvents GotEvents
        , Ports.searchClosed StreamClosed
        ]



-- 画面


pagePadding : Model -> Int
pagePadding model =
    if Model.isNarrow model then
        12

    else
        24


sidebarWidth : Int
sidebarWidth =
    236


view : Model -> Element Msg
view model =
    column [ width fill, height fill ]
        [ header model
        , if model.phase == Idle then
            welcome model

          else
            results model
        ]


header : Model -> Element Msg
header model =
    let
        brand =
            link [ Font.size Theme.size.lg, Font.semiBold, Font.color Theme.ink, Font.letterSpacing 0.2, Border.rounded 4 ]
                { url = "/", label = text "meguri" }

        field =
            column [ width (maximum 760 fill), spacing 6 ] [ box, smart ]

        smartLabel =
            if model.cloudflare then
                "空箱・交換用部品などを商品名で除く"

            else
                "スマートフィルター（探している物そのものでない出品を外す）"

        smart =
            Input.checkbox [ spacing 6, Font.size Theme.size.sm, Font.color Theme.ink2 ]
                { onChange = SmartToggled
                , icon = Filters.box
                , checked = model.smart
                , label = Input.labelRight [ width fill ] (paragraph [ spacing 4 ] [ text smartLabel ])
                }

        box =
            row [ width fill, spacing 8 ]
                [ Input.text
                    [ width fill
                    , paddingXY 12 10
                    , Font.size Theme.size.lg
                    , Border.width 1
                    , Border.color Theme.lineStrong
                    , Border.rounded 8
                    , onEnter Submitted
                    , Input.focusedOnLoad
                    ]
                    { onChange = QueryChanged
                    , text = model.query
                    , placeholder = Just (Input.placeholder [ Font.color Theme.muted ] (text "探す物と条件（例：ソニー WH-1000XM5 中古 3万以下）"))
                    , label = Input.labelHidden "探す物と条件"
                    }
                , Input.button
                    [ Background.color Theme.accent
                    , Font.color Theme.surface
                    , Font.medium
                    , paddingXY 16 11
                    , Border.rounded 8
                    , mouseOver [ Background.color Theme.accentHover ]
                    , mouseDown [ Background.color Theme.accentHover ]
                    ]
                    { onPress = Just Submitted, label = row [ spacing 6 ] [ Icon.search 16, text "探す" ] }
                ]
    in
    el [ width fill, Border.widthEach { top = 0, right = 0, bottom = 1, left = 0 }, Border.color Theme.line, Region.navigation ]
        (if Model.isNarrow model then
            column [ width fill, paddingXY (pagePadding model) 10, spacing 8 ] [ brand, field ]

         else
            row [ width fill, paddingXY (pagePadding model) 12, spacing 24 ] [ brand, field ]
        )


{-| Enter で送る。かな漢字変換を確定する Enter では送らない
-}
onEnter : msg -> Attribute msg
onEnter msg =
    htmlAttribute
        (Html.Events.on "keydown"
            (Decode.map3 (\key composing code -> key == "Enter" && not composing && code /= 229)
                (Decode.field "key" Decode.string)
                (Decode.oneOf [ Decode.field "isComposing" Decode.bool, Decode.succeed False ])
                (Decode.oneOf [ Decode.field "keyCode" Decode.int, Decode.succeed 0 ])
                |> Decode.andThen
                    (\enter ->
                        if enter then
                            Decode.succeed msg

                        else
                            Decode.fail "ほかのキー"
                    )
            )
        )


welcome : Model -> Element Msg
welcome model =
    column [ width (maximum 640 fill), centerX, paddingXY (pagePadding model) 56, spacing Theme.gap.lg, Region.mainContent ]
        [ paragraph [ Font.size Theme.size.xl, Font.semiBold, Region.heading 1, spacing 8 ] [ text "欲しい物を、ふだんの言葉で入れる" ]
        , paragraph [ Font.color Theme.ink2, spacing 8 ]
            [ text "製品名と条件（新品か中古か、予算）を書くと、モール・量販店・リユース店・フリマ・オークションをまとめて当たり、払う額の安い順に並べる。安い候補は購入ページまで開いて、価格・送料・在庫を確かめる。" ]
        , column [ spacing Theme.gap.sm ]
            (el [ Font.size Theme.size.sm, Font.color Theme.muted ] (text "書き方の例")
                :: List.map
                    (\q ->
                        Input.button [ Font.color Theme.accent, mouseOver [ Font.color Theme.accentHover ], Border.rounded 4 ]
                            { onPress = Just (ExampleChosen q), label = text q }
                    )
                    [ "ソニー WH-1000XM5 中古 3万以下", "iPad mini 第6世代 64GB", "ダイソン V12 新品で安いところ" ]
            )
        , Saved.list model
        ]


results : Model -> Element Msg
results model =
    let
        narrow =
            Model.isNarrow model

        pad =
            pagePadding model

        gridWidth =
            Basics.min model.width 1560
                - (2 * pad)
                - 16
                - (if narrow then
                    0

                   else
                    sidebarWidth + 28
                  )

        shownList =
            Model.visible model

        main_ =
            column [ width fill, alignTop, spacing Theme.gap.md, Region.mainContent ]
                [ status model (List.length shownList)
                , if narrow && model.filtersOpen then
                    el [ width fill, padding 14, Background.color Theme.panel, Border.rounded Theme.radius ] (Filters.view model)

                  else
                    none
                , Reach.view model
                , grid model gridWidth shownList
                ]
    in
    column [ width (maximum 1560 fill), centerX, paddingXY pad 14, spacing Theme.gap.md ]
        [ planLine model
        , Journey.view model
        , Saved.banner model
        , Conclusion.view model
        , if narrow then
            main_

          else
            row [ width fill, spacing 28 ]
                [ el [ width (px sidebarWidth), alignTop, padding 14, Background.color Theme.panel, Border.rounded Theme.radius, Region.aside ] (Filters.view model)
                , main_
                ]
        ]


{-| 文をどう読んだか（計画）。解釈しなかったなら、その理由
-}
planLine : Model -> Element Msg
planLine model =
    case model.interpretation of
        Nothing ->
            case model.phase of
                Opening _ ->
                    el [ Font.size Theme.size.sm, Font.color Theme.ink2, height (px 26) ] (el [ centerY ] (text "保存した結果を開いている…"))

                _ ->
                    none

        Just i ->
            wrappedRow [ width fill, spacing 6, Font.size Theme.size.sm ]
                (List.map (chip Theme.accentSoft Theme.ink) i.plan.terms
                    ++ List.map (chip Theme.panel Theme.ink2) (conditions model.cloudflare i.plan)
                    ++ [ case ( i.note, i.by ) of
                            ( Just note, _ ) ->
                                el [ Font.color Theme.warn, paddingXY 4 0 ] (text note)

                            ( Nothing, Just by ) ->
                                el [ Font.color Theme.muted, paddingXY 4 0, Font.size Theme.size.xs ] (text ("この条件で探す（文の解釈：" ++ by ++ "）"))

                            ( Nothing, Nothing ) ->
                                none
                       ]
                )


chip : Color -> Color -> String -> Element msg
chip bg fg label =
    el [ Background.color bg, Font.color fg, paddingXY 9 4, Border.rounded 6, Theme.numbers ] (text label)


conditions : Bool -> Plan -> List String
conditions cloudflare p =
    List.filterMap identity
        [ case p.market of
            Api.AnyMarket ->
                Nothing

            Api.NewOnly ->
                Just "新品だけ"

            Api.UsedOnly ->
                Just "中古だけ"
        , case ( p.minPrice, p.maxPrice ) of
            ( Just lo, Just hi ) ->
                Just (Format.yen lo ++ "〜" ++ Format.yen hi)

            ( Just lo, Nothing ) ->
                Just (Format.yen lo ++ "以上")

            ( Nothing, Just hi ) ->
                Just (Format.yen hi ++ "以下")

            ( Nothing, Nothing ) ->
                Nothing
        ]
        ++ (case p.smart of
                Just _ ->
                    if cloudflare then
                        [ "商品名で空箱・交換用部品などを除外" ]

                    else
                        [ "スマートフィルター" ]

                Nothing ->
                    []
           )
        ++ List.map (\w -> "名前に「" ++ w ++ "」を含む") p.has
        ++ List.map (\w -> "名前に「" ++ w ++ "」を含まない") p.lacks


{-| 件数と、絞り込み・保存・並べ替え。進み具合は、上の道のり（View.Journey）に出す
-}
status : Model -> Int -> Element Msg
status model count =
    let
        narrow =
            Model.isNarrow model

        total =
            Dict.size model.findings

        counted =
            row [ spacing 8, Theme.numbers ]
                [ el [ Font.medium ] (text (String.fromInt count ++ " 件"))
                , if count < total then
                    el [ Font.color Theme.ink2 ] (text ("全 " ++ String.fromInt total ++ " 件から絞り込み"))

                  else
                    none
                , if model.phase == Halted then
                    el [ Font.color Theme.ink2 ] (text "途中で止めた")

                  else
                    none
                ]

        filterButton =
            Input.button (quietStyle ++ [ Font.color Theme.ink ])
                { onPress = Just FiltersOpenToggled, label = row [ spacing 6 ] [ Icon.filter 14, text "絞り込み" ] }

        shown =
            not (List.member model.phase [ Reading, Idle ]) && (model.phase /= Looking || total > 0)
    in
    column [ width fill, spacing Theme.gap.sm, Font.size Theme.size.sm ]
        [ case model.phase of
            Broke why ->
                row [ width fill, spacing 12, paddingXY 12 10, Background.color Theme.dangerSoft, Font.color Theme.danger, Border.rounded Theme.radius ]
                    [ paragraph [ spacing 4 ] [ text why ], el [ alignRight ] (quiet "もう一度探す" Retried) ]

            _ ->
                none
        , if not shown then
            none

          else if narrow then
            column [ width fill, spacing Theme.gap.sm ]
                [ row [ width fill, spacing 12 ] [ counted, el [ alignRight ] (Saved.control model) ]
                , row [ width fill, spacing 8 ] [ filterButton, el [ alignRight ] (sortControl True model.sort) ]
                ]

          else
            row [ width fill, spacing 12 ]
                [ counted
                , row [ alignRight, spacing 8 ] [ Saved.control model, sortControl False model.sort ]
                ]
        ]


sortControl : Bool -> Sort -> Element Msg
sortControl narrow current =
    let
        option s label =
            Input.button
                [ paddingXY 10 6
                , Border.rounded 5
                , Font.color
                    (if s == current then
                        Theme.ink

                     else
                        Theme.ink2
                    )
                , Background.color
                    (if s == current then
                        Theme.surface

                     else
                        Theme.panel
                    )
                , Font.medium
                ]
                { onPress = Just (SortChosen s), label = text label }
    in
    row [ padding 2, spacing 2, Background.color Theme.panel, Border.rounded 7, Region.description "並べ替え" ]
        [ option Cheapest "安い順", option Effective
            (if narrow then
                "実質"

             else
                "実質の安い順"
            ), option Dearest "高い順" ]


grid : Model -> Int -> List Api.Finding -> Element Msg
grid model gridWidth list =
    let
        gap =
            12

        minCard =
            if model.width < 520 then
                150

            else
                208

        cols =
            Basics.max 1 ((gridWidth + gap) // (minCard + gap))

        cardWidth =
            (gridWidth - gap * (cols - 1)) // cols

        rows items toCard =
            chunk cols items
                |> List.map (\r -> row [ spacing gap ] (List.map toCard r))
    in
    if List.isEmpty list then
        case model.phase of
            Looking ->
                if Dict.isEmpty model.findings then
                    column [ spacing gap ] (rows (List.range 1 (cols * 2)) (\_ -> Card.skeleton cardWidth))

                else
                    empty model

            Reading ->
                column [ spacing gap ] (rows (List.range 1 (cols * 2)) (\_ -> Card.skeleton cardWidth))

            _ ->
                empty model

    else
        column [ width fill, spacing Theme.gap.lg ]
            [ Keyed.column [ spacing gap ]
                (chunk cols (List.take model.shown list)
                    |> List.map
                        (\r ->
                            ( Maybe.withDefault "" (Maybe.map .url (List.head r))
                            , row [ spacing gap ] (List.map (Lazy.lazy2 Card.view cardWidth) r)
                            )
                        )
                )
            , if List.length list > model.shown then
                el [ centerX ] (quiet ("さらに " ++ String.fromInt (Basics.min Model.pageSize (List.length list - model.shown)) ++ " 件を出す") MoreShown)

              else
                none
            ]


{-| 見せる売り物が無いとき。なぜ無いのかと、次にできることを言う
-}
empty : Model -> Element Msg
empty model =
    let
        total =
            Dict.size model.findings
    in
    column [ width (maximum 560 fill), paddingXY 0 32, spacing Theme.gap.md ]
        (if total > 0 then
            [ paragraph [ Font.medium, spacing 6 ] [ text ("絞り込みに合う売り物が無い（届いているのは " ++ String.fromInt total ++ " 件）。") ]
            , paragraph [ Font.color Theme.ink2, spacing 6 ] [ text "左の「種類」で、オークションや売り切れも出せる。価格の欄を空にすると、額での絞り込みを外せる。" ]
            ]

         else if model.phase == Looking then
            [ paragraph [ Font.color Theme.ink2 ] [ text "まだ届いていない。" ] ]

         else
            case model.phase of
                Complete ->
                    [ paragraph [ Font.medium, spacing 6 ] [ text "条件に合う売り物が見つからなかった。" ]
                    , paragraph [ Font.color Theme.ink2, spacing 6 ]
                        [ text "上の条件（価格の幅・名前に含む語）が厳しすぎないかを見る。型番だけにする、予算を書かない、などで文を書き直すと、条件が変わる。読めなかった販路は、上のリンクから自分で開ける。" ]
                    ]

                Halted ->
                    [ paragraph [ Font.color Theme.ink2 ] [ text "売り物が届く前に止めた。" ] ]

                _ ->
                    -- 失敗の理由は、上の帯に出ている
                    []
        )


chunk : Int -> List a -> List (List a)
chunk n list =
    if List.isEmpty list then
        []

    else
        List.take n list :: chunk n (List.drop n list)
