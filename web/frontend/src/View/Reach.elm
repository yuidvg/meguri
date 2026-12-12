module View.Reach exposing (progress, view)

{-| どこまで探したか：自動では読めなかった販路（自分で開くリンク）と、条件が外した数。
-}

import Api.Generated as Api exposing (Coverage, Tally)
import Dict
import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Element.Input as Input
import Model exposing (Model, Msg(..))
import UI.Icon as Icon
import UI.Theme as Theme


{-| 自動で当たる検索のうち、終わった数と全部の数
-}
progress : Model -> { done : Int, total : Int }
progress model =
    let
        auto =
            List.filter (\c -> not (List.member c.status [ Api.NeedsBrowser, Api.OutOfScope, Api.BlockedBefore ])) (Dict.values model.coverage)
    in
    { done = List.length (List.filter (\c -> c.status /= Api.Pending) auto), total = List.length auto }


view : Model -> Element Msg
view model =
    let
        rows =
            Dict.values model.coverage

        browser =
            List.filter (\c -> c.status == Api.NeedsBrowser) rows

        blocked =
            List.filter (\c -> List.member c.status [ Api.Blocked, Api.BlockedBefore ]) rows

        failed =
            List.filter (\c -> List.member c.status [ Api.Stopped, Api.TimedOut, Api.Failed ]) rows

        missed =
            names (browser ++ blocked ++ failed)
    in
    if List.isEmpty missed then
        none

    else
        column
            [ width fill
            , Background.color Theme.panel
            , Border.rounded Theme.radius
            , Font.size Theme.size.sm
            , Font.color Theme.ink
            ]
            (Input.button [ width fill, paddingXY 12 10, Border.rounded Theme.radius ]
                { onPress = Just ReachToggled
                , label =
                    row [ width fill, spacing 8 ]
                        [ el [ Font.color Theme.ink2 ]
                            (if model.reachOpen then
                                Icon.chevronDown 16

                             else
                                Icon.chevronRight 16
                            )
                        , paragraph [ spacing 4 ]
                            [ el [ Font.medium ] (text ("自動では読めなかった販路 " ++ String.fromInt (List.length missed)))
                            , el [ Font.color Theme.ink2 ] (text ("　" ++ String.join "、" (List.take 4 missed) ++ more missed))
                            ]
                        ]
                }
                :: (if model.reachOpen then
                        [ column [ width fill, paddingEach { top = 2, right = 12, bottom = 14, left = 36 }, spacing Theme.gap.lg ]
                            (List.filterMap identity
                                [ group "ブラウザで開く販路（検索結果のページを自分で開く）" browser
                                , group "ブロックされた販路" blocked
                                , group "時間切れ・失敗" failed
                                , Maybe.andThen excluded model.tally
                                ]
                            )
                        ]

                    else
                        []
                   )
            )


more : List String -> String
more missed =
    if List.length missed > 4 then
        " ほか"

    else
        ""


names : List Coverage -> List String
names rows =
    List.foldr
        (\c acc ->
            if List.member c.siteName acc then
                acc

            else
                c.siteName :: acc
        )
        []
        rows


group : String -> List Coverage -> Maybe (Element Msg)
group label rows =
    if List.isEmpty rows then
        Nothing

    else
        Just
            (column [ width fill, spacing Theme.gap.sm ]
                [ el [ Font.size Theme.size.xs, Font.color Theme.ink2 ] (text label)
                , wrappedRow [ width fill, spacing 14 ] (List.map (entry (List.length (names rows) < List.length rows)) rows)
                ]
            )


{-| 販路1つ（検索1回）。開けるURLがあれば、リンクにする
-}
entry : Bool -> Coverage -> Element Msg
entry several c =
    let
        label =
            if several then
                c.siteName
                    ++ (case c.market of
                            Api.New ->
                                "（新品）"

                            Api.Used ->
                                "（中古）"
                       )

            else
                c.siteName

        why =
            if c.status == Api.NeedsBrowser || c.statusText == "" then
                none

            else
                el [ Font.color Theme.muted, Font.size Theme.size.xs ] (text c.statusText)
    in
    case List.head c.links of
        Just url ->
            row [ spacing 6 ]
                [ newTabLink [ Font.color Theme.accent, mouseOver [ Font.color Theme.accentHover ], Border.rounded 4 ]
                    { url = url, label = row [ spacing 3 ] [ text label, Icon.external 13 ] }
                , why
                ]

        Nothing ->
            row [ spacing 6 ] [ text label, why ]


excluded : Tally -> Maybe (Element Msg)
excluded t =
    let
        lines =
            List.filter (\e -> e.count > 0) (t.excluded ++ t.excludedAfterRead)
    in
    if List.isEmpty lines then
        Nothing

    else
        Just
            (column [ width fill, spacing Theme.gap.sm ]
                [ el [ Font.size Theme.size.xs, Font.color Theme.ink2 ]
                    (text ("条件で外した数（一覧で見かけた " ++ String.fromInt t.sighted ++ " 件のうち）"))
                , wrappedRow [ width fill, spacing 14, Theme.numbers ]
                    (List.map (\e -> text (e.by ++ "に合わない " ++ String.fromInt e.count)) lines)
                ]
            )
