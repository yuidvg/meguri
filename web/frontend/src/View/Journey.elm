module View.Journey exposing (view)

{-| 探しているあいだの道のり。

上の段は、どこまで来たか（文を読む → 販路を探す → 購入ページを確かめる → 結論）。
4つが終われば終わりで、終わったらこの欄は消える。
下の段は、売り物が届いた販路を、届いた順に並べる（販路のアイコンと、集まった数）。

-}

import Api.Generated as Api
import Dict exposing (Dict)
import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Element.Region as Region
import Html
import Html.Attributes
import Html.Events
import Json.Decode as Decode
import Model exposing (Concluding(..), Model, Msg(..), Phase(..))
import Set
import UI.Button as Button
import UI.Icon as Icon
import UI.Theme as Theme
import View.Reach as Reach


{-| 道のりの1歩の進み具合
-}
type Step
    = Ahead
      -- 進んでいる。分かるなら、終わった数と全部の数
    | Going (Maybe ( Int, Int ))
    | Done


view : Model -> Element Msg
view model =
    if running model then
        column
            [ width fill
            , spacing Theme.gap.md
            , padding
                (if Model.isNarrow model then
                    12

                 else
                    14
                )
            , Background.color Theme.panel
            , Border.rounded Theme.radius
            , Region.description "探している道のり"
            ]
            [ head model, steps model, gathered model ]

    else
        none


{-| 探し始めてから、結論を書き終えるまで
-}
running : Model -> Bool
running model =
    case model.phase of
        Reading ->
            True

        Looking ->
            True

        Complete ->
            model.conclusion == Writing

        _ ->
            False


searches : Model -> Step
searches model =
    let
        p =
            Reach.progress model
    in
    case model.phase of
        Reading ->
            Ahead

        Looking ->
            if p.total == 0 then
                Going Nothing

            else if p.done < p.total then
                Going (Just ( p.done, p.total ))

            else
                Done

        _ ->
            Done


pages : Model -> Step
pages model =
    case ( model.phase, model.tally ) of
        ( Reading, _ ) ->
            Ahead

        ( Looking, Just t ) ->
            if t.toRead > 0 then
                Going (Just ( t.readDone, t.toRead ))

            else
                Ahead

        ( Looking, Nothing ) ->
            Ahead

        _ ->
            Done


concluding : Model -> Step
concluding model =
    case model.conclusion of
        Writing ->
            Going Nothing

        Written _ ->
            Done

        _ ->
            Ahead


{-| いま何をしていて、あと何が残っているか。右に、止めるボタン
-}
head : Model -> Element Msg
head model =
    let
        left state label =
            case state of
                Going (Just ( done, total )) ->
                    Just (label ++ " " ++ String.fromInt (total - done))

                Going Nothing ->
                    Just label

                Ahead ->
                    Just label

                Done ->
                    Nothing

        remaining =
            if model.phase == Reading then
                [ "文を読む", "販路を探す", "購入ページを確かめる", "結論を書く" ]

            else
                List.filterMap identity
                    [ left (searches model) "販路の検索"
                    , left (pages model) "購入ページ"
                    , left (concluding model) "結論"
                    ]
    in
    row [ width fill, spacing 12 ]
        [ paragraph [ width fill, spacing 6, Font.size Theme.size.sm, Theme.numbers ]
            [ el [ Font.medium ] (text "探している")
            , el [ Font.color Theme.ink2 ] (text ("　残り：" ++ String.join "・" remaining))
            ]
        , if model.phase == Looking then
            el [ alignRight, alignTop, Font.size Theme.size.sm ] (Button.quiet "止める" StopPressed)

          else
            none
        ]


steps : Model -> Element Msg
steps model =
    let
        narrow =
            Model.isNarrow model

        reading =
            if model.phase == Reading then
                Going Nothing

            else
                Done
    in
    row [ width fill, spacing 6 ]
        [ step "文を読む" reading
        , step "販路を探す" (searches model)
        , step
            (if narrow then
                "購入ページ"

             else
                "購入ページを確かめる"
            )
            (pages model)
        , step "結論" (concluding model)
        ]


{-| 1歩：上に進み具合の線、下に名前と数
-}
step : String -> Step -> Element msg
step label state =
    let
        track children =
            row [ width fill, height (px 4), Border.rounded 2, clip, Background.color Theme.line ] children

        bar =
            case state of
                Ahead ->
                    track []

                Done ->
                    track [ el [ width fill, height fill, Background.color Theme.accent ] none ]

                Going Nothing ->
                    track [ el [ width fill, height fill, htmlAttribute (Html.Attributes.class "journey-busy") ] none ]

                Going (Just ( done, total )) ->
                    track
                        [ el [ width (fillPortion (Basics.max 1 done)), height fill, Background.color Theme.accent, htmlAttribute (Html.Attributes.class "journey-fill") ] none
                        , el [ width (fillPortion (Basics.max 0 (total - done))), height fill, htmlAttribute (Html.Attributes.class "journey-fill") ] none
                        ]

        ( fg, weight ) =
            case state of
                Ahead ->
                    ( Theme.muted, Font.regular )

                Going _ ->
                    ( Theme.ink, Font.medium )

                Done ->
                    ( Theme.ink2, Font.regular )

        detail =
            case state of
                Going (Just ( done, total )) ->
                    String.fromInt done ++ " / " ++ String.fromInt total

                Going Nothing ->
                    "進めている"

                Done ->
                    "済み"

                Ahead ->
                    "これから"
    in
    column [ width fill, spacing 6, alignTop ]
        [ bar
        , column [ width fill, spacing 2 ]
            [ row [ spacing 3, Font.size Theme.size.xs, Font.color fg, weight ]
                [ if state == Done then
                    el [ Font.color Theme.accent ] (Icon.check 12)

                  else
                    none
                , text label
                ]
            , el [ Font.size Theme.size.xs, Font.color Theme.muted, Theme.numbers ] (text detail)
            ]
        ]


{-| 販路ごとの名前とアイコン。検索の行と、届いた売り物の両方から集める
（モールの中の店のように、検索の行に無い販路の売り物も届く）
-}
sites : Model -> Dict String { name : String, icon : Maybe String }
sites model =
    let
        fromCoverage =
            List.foldl (\c -> Dict.insert c.site { name = c.siteName, icon = c.icon }) Dict.empty (Dict.values model.coverage)
    in
    List.foldl
        (\x acc ->
            if Dict.member x.site acc then
                acc

            else
                Dict.insert x.site { name = x.siteName, icon = x.icon } acc
        )
        fromCoverage
        (Dict.values model.findings)


gathered : Model -> Element Msg
gathered model =
    let
        narrow =
            Model.isNarrow model

        known =
            sites model

        counts =
            List.foldl (\x -> Dict.update x.site (\n -> Just (Maybe.withDefault 0 n + 1))) Dict.empty (Dict.values model.findings)

        arrived =
            List.filterMap (\site -> Maybe.map (\n -> ( site, n )) (Dict.get site counts)) model.arrived

        tried =
            List.filter (\c -> not (List.member c.status Reach.notTried)) (Dict.values model.coverage)

        distinct rows =
            Set.toList (Set.fromList (List.map .site rows))

        waiting =
            distinct (List.filter (\c -> c.status == Api.Pending) tried)

        settled =
            List.filter (\site -> not (List.member site waiting) && not (Dict.member site counts)) (distinct tried)

        unread =
            distinct (List.filter (\c -> List.member c.status [ Api.Blocked, Api.Unreadable, Api.Stopped, Api.TimedOut, Api.Failed ]) tried)
                |> List.filter (\site -> List.member site settled)

        most =
            if narrow then
                14

            else
                44

        info site =
            Maybe.withDefault { name = site, icon = Nothing } (Dict.get site known)

        headline =
            if List.isEmpty arrived then
                el [ Font.size Theme.size.sm, Font.color Theme.ink2 ] (text "売り物は、まだ届いていない")

            else
                paragraph [ Font.size Theme.size.sm, Theme.numbers, spacing 6 ]
                    [ el [ Font.medium ] (text (String.fromInt (List.length arrived) ++ " 販路から " ++ String.fromInt (Dict.size model.findings) ++ " 件"))
                    , el [ Font.color Theme.ink2 ] (text "　届いた順")
                    ]

        rest =
            List.filterMap identity
                [ if List.length settled - List.length unread > 0 then
                    Just ("売り物なし " ++ String.fromInt (List.length settled - List.length unread))

                  else
                    Nothing
                , if List.isEmpty unread then
                    Nothing

                  else
                    Just ("読めなかった " ++ String.fromInt (List.length unread))
                ]
    in
    if model.phase == Reading then
        none

    else
        column [ width fill, spacing Theme.gap.sm ]
            [ headline
            , if List.isEmpty arrived then
                none

              else
                wrappedRow [ width fill, spacing 6 ]
                    (List.map (\( site, n ) -> chip model narrow site (info site) n) arrived)
            , if List.isEmpty waiting && List.isEmpty rest then
                none

              else
                wrappedRow [ width fill, spacing 6, Font.size Theme.size.xs, Font.color Theme.muted, Theme.numbers ]
                    ((if List.isEmpty waiting then
                        []

                      else
                        el [ paddingEach { top = 0, right = 2, bottom = 0, left = 0 } ] (text ("まだ探している " ++ String.fromInt (List.length waiting)))
                            :: List.map (\site -> el [ htmlAttribute (Html.Attributes.class "gather-wait"), htmlAttribute (Html.Attributes.title (info site).name) ] (icon model site (info site))) (List.take most waiting)
                            ++ (if List.length waiting > most then
                                    [ text ("ほか " ++ String.fromInt (List.length waiting - most)) ]

                                else
                                    []
                               )
                     )
                        ++ (if List.isEmpty rest then
                                []

                            else
                                [ el [ paddingEach { top = 0, right = 0, bottom = 0, left = 6 } ] (text (String.join "・" rest)) ]
                           )
                    )
            ]


{-| 売り物が届いた販路：アイコン・名前・集まった数。数が変わるたびに、数が下から入る
-}
chip : Model -> Bool -> String -> { name : String, icon : Maybe String } -> Int -> Element Msg
chip model narrow site info n =
    row
        [ spacing 6
        , paddingXY 8 5
        , Background.color Theme.surface
        , Border.rounded 8
        , Font.size Theme.size.xs
        , htmlAttribute (Html.Attributes.class "gather-in")
        , htmlAttribute (Html.Attributes.title (info.name ++ "：" ++ String.fromInt n ++ " 件"))
        ]
        [ icon model site info
        , if narrow then
            none

          else
            el [ Font.color Theme.ink2 ] (text info.name)
        , el
            [ Font.medium
            , Font.color Theme.ink
            , Theme.numbers
            , -- 同じ動きを2つの名前で持ち、数が変わるたびに入れ替えて、動きをやり直させる
              htmlAttribute
                (Html.Attributes.class
                    (if modBy 2 n == 0 then
                        "tick-a"

                     else
                        "tick-b"
                    )
                )
            ]
            (text (String.fromInt n))
        ]


{-| 販路のアイコン（そのサイトの favicon）。無いか、読めなければ、名前の頭文字
-}
icon : Model -> String -> { name : String, icon : Maybe String } -> Element Msg
icon model site info =
    let
        box =
            el [ width (px 16), height (px 16) ]
    in
    case ( info.icon, Set.member site model.iconless ) of
        ( Just src, False ) ->
            box
                (html
                    (Html.img
                        [ Html.Attributes.src src
                        , Html.Attributes.alt ""
                        , Html.Attributes.class "site-icon"
                        , Html.Attributes.attribute "decoding" "async"
                        , Html.Attributes.attribute "referrerpolicy" "no-referrer"
                        , Html.Events.on "error" (Decode.succeed (IconFailed site))
                        ]
                        []
                    )
                )

        _ ->
            el
                [ width (px 16)
                , height (px 16)
                , Background.color Theme.muted
                , Border.rounded 4
                , Font.color Theme.surface
                , Font.size 10
                , Font.medium
                ]
                (el [ centerX, centerY ] (text (String.left 1 info.name)))
