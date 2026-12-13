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
import Model exposing (Concluding(..), Model, Msg(..), Phase(..), Sort(..))
import Ports
import Set
import UI.Icon as Icon
import UI.Theme as Theme
import Url exposing (Url)
import Url.Parser
import Url.Parser.Query
import View.Card as Card
import View.Conclusion as Conclusion
import View.Filters as Filters
import View.Reach as Reach


main : Program { width : Int, height : Int } Model Msg
main =
    Browser.application
        { init = init
        , view = \model -> { title = title model, body = [ layoutWith { options = [ focusStyle focus ] } [ Theme.family, Font.size Theme.size.md, Font.color Theme.ink, Background.color Theme.surface ] (view model) ] }
        , update = update
        , subscriptions = subscriptions
        , onUrlChange = UrlChanged
        , onUrlRequest = UrlRequested
        }


focus : FocusStyle
focus =
    { borderColor = Just Theme.accent
    , backgroundColor = Nothing
    , shadow = Just { color = Theme.accentSoft, offset = ( 0, 0 ), blur = 0, size = 3 }
    }


title : Model -> String
title model =
    if model.asked == "" then
        "meguri"

    else
        model.asked ++ " - meguri"



-- 状態


init : { width : Int, height : Int } -> Url -> Nav.Key -> ( Model, Cmd Msg )
init flags url key =
    let
        model =
            { key = key
            , width = flags.width
            , query = ""
            , asked = ""
            , phase = Idle
            , interpretation = Nothing
            , findings = Dict.empty
            , coverage = Dict.empty
            , tally = Nothing
            , conclusion = NotAsked
            , filters = Model.defaultFilters
            , sort = Cheapest
            , shown = Model.pageSize
            , filtersOpen = False
            , reachOpen = False
            }
    in
    case asked url of
        Just q ->
            start q model

        Nothing ->
            ( model, Cmd.none )


{-| URL の ?q= にある文
-}
asked : Url -> Maybe String
asked url =
    Url.Parser.parse (Url.Parser.query (Url.Parser.Query.string "q")) { url | path = "" }
        |> Maybe.andThen identity
        |> Maybe.map String.trim
        |> Maybe.andThen
            (\q ->
                if q == "" then
                    Nothing

                else
                    Just q
            )


{-| 文を計画にするところから、探し始める。前の検索は止める
-}
start : String -> Model -> ( Model, Cmd Msg )
start q model =
    ( { model
        | query = q
        , asked = q
        , phase = Reading
        , interpretation = Nothing
        , findings = Dict.empty
        , coverage = Dict.empty
        , tally = Nothing
        , conclusion = NotAsked
        , filters = Model.defaultFilters
        , shown = Model.pageSize
        , reachOpen = False
      }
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
            case asked url of
                Just q ->
                    if q == model.asked then
                        ( model, Cmd.none )

                    else
                        start q model

                Nothing ->
                    ( { model | phase = Idle, asked = "", query = "", findings = Dict.empty, coverage = Dict.empty, tally = Nothing, interpretation = Nothing, conclusion = NotAsked }
                    , Ports.searchCancel ()
                    )

        Resized w ->
            ( { model | width = w }, Cmd.none )

        QueryChanged q ->
            ( { model | query = q }, Cmd.none )

        Submitted ->
            submit (String.trim model.query) model

        ExampleChosen q ->
            submit q model

        GotPlan q result ->
            if q /= model.asked || model.phase /= Reading then
                ( model, Cmd.none )

            else
                case result of
                    Ok i ->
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
        ( { model | phase = Broke "文が長すぎる（300字まで）。", findings = Dict.empty, coverage = Dict.empty, tally = Nothing, interpretation = Nothing, conclusion = NotAsked }
        , Ports.searchCancel ()
        )

    else
        let
            ( next, cmd ) =
                start q model
        in
        if q == model.asked then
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
            row [ width (maximum 760 fill), spacing 8 ]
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
            if model.phase == Reading then
                el [ Font.size Theme.size.sm, Font.color Theme.ink2, height (px 26) ] (el [ centerY ] (text "文を読んでいる…"))

            else
                none

        Just i ->
            wrappedRow [ width fill, spacing 6, Font.size Theme.size.sm ]
                (List.map (chip Theme.accentSoft Theme.ink) i.plan.terms
                    ++ List.map (chip Theme.panel Theme.ink2) (conditions i.plan)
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


conditions : Plan -> List String
conditions p =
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
        ++ List.map (\w -> "名前に「" ++ w ++ "」を含む") p.has
        ++ List.map (\w -> "名前に「" ++ w ++ "」を含まない") p.lacks


{-| 件数・進み具合・並べ替え
-}
status : Model -> Int -> Element Msg
status model count =
    let
        total =
            Dict.size model.findings

        p =
            Reach.progress model

        pages =
            case model.tally of
                Just t ->
                    if t.toRead > 0 then
                        "・購入ページ " ++ String.fromInt t.readDone ++ "/" ++ String.fromInt t.toRead

                    else
                        ""

                Nothing ->
                    ""

        counted =
            String.fromInt count
                ++ " 件"
                ++ (if count < total then
                        "（全 " ++ String.fromInt total ++ " 件から絞り込み）"

                    else
                        ""
                   )

        left =
            case model.phase of
                Looking ->
                    wrappedRow [ spacing 12 ]
                        [ el [ Font.medium ] (text counted)
                        , el [ Font.color Theme.ink2 ] (text ("探している：販路の検索 " ++ String.fromInt p.done ++ "/" ++ String.fromInt p.total ++ pages))
                        , quiet "止める" StopPressed
                        ]

                Reading ->
                    none

                Complete ->
                    el [ Font.medium ] (text counted)

                Halted ->
                    row [ spacing 12 ] [ el [ Font.medium ] (text counted), el [ Font.color Theme.ink2 ] (text "途中で止めた") ]

                Broke _ ->
                    el [ Font.medium ] (text counted)

                Idle ->
                    none
    in
    column [ width fill, spacing Theme.gap.sm ]
        [ case model.phase of
            Broke why ->
                row [ width fill, spacing 12, paddingXY 12 10, Background.color Theme.dangerSoft, Font.color Theme.danger, Border.rounded Theme.radius, Font.size Theme.size.sm ]
                    [ paragraph [ spacing 4 ] [ text why ], el [ alignRight ] (quiet "もう一度探す" Retried) ]

            _ ->
                none
        , wrappedRow [ width fill, spacing 12, Font.size Theme.size.sm, Theme.numbers ]
            [ left
            , row [ alignRight, spacing 8 ]
                [ if Model.isNarrow model then
                    Input.button (quietStyle ++ [ Font.color Theme.ink ])
                        { onPress = Just FiltersOpenToggled, label = row [ spacing 6 ] [ Icon.filter 14, text "絞り込み" ] }

                  else
                    none
                , sortControl model.sort
                ]
            ]
        ]


quietStyle : List (Attribute msg)
quietStyle =
    [ paddingXY 10 6
    , Border.width 1
    , Border.color Theme.lineStrong
    , Border.rounded 6
    , Background.color Theme.surface
    , mouseOver [ Background.color Theme.panel ]
    ]


quiet : String -> Msg -> Element Msg
quiet label msg =
    Input.button (quietStyle ++ [ Font.color Theme.ink ]) { onPress = Just msg, label = text label }


sortControl : Sort -> Element Msg
sortControl current =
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
        [ option Cheapest "安い順", option Dearest "高い順" ]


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
