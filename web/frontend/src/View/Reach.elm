module View.Reach exposing (notTried, progress, view)

{-| どこまで探したか：取りに行って読めなかった販路（この検索で返った結果と、自分で開くリンク）、
取りに行けない販路、条件が外した数。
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


{-| 取りに行かない検索（取りに行けないと、初めから決まっているもの）
-}
notTried : List Api.StatusKind
notTried =
    [ Api.NeedsBrowser, Api.OutOfScope, Api.BlockedBefore, Api.StoppedBefore ]


{-| 取りに行く検索のうち、終わった数と全部の数
-}
progress : Model -> { done : Int, total : Int }
progress model =
    let
        tried =
            List.filter (\c -> not (List.member c.status notTried)) (Dict.values model.coverage)
    in
    { done = List.length (List.filter (\c -> c.status /= Api.Pending) tried), total = List.length tried }


view : Model -> Element Msg
view model =
    let
        rows =
            Dict.values model.coverage

        having kinds =
            List.filter (\c -> List.member c.status kinds) rows

        -- 取りに行って、読めなかった（この検索での結果）
        blocked =
            having [ Api.Blocked ]

        unreadable =
            having [ Api.Unreadable ]

        failed =
            having [ Api.Stopped, Api.TimedOut, Api.Failed ]

        -- 取りに行っていない（検索URLを組み立てられない・カタログの記録）
        noUrl =
            having [ Api.NeedsBrowser ]

        recorded =
            having [ Api.BlockedBefore, Api.StoppedBefore ]

        missed =
            names (blocked ++ unreadable ++ failed)

        untried =
            names (noUrl ++ recorded)
    in
    if List.isEmpty missed && List.isEmpty untried then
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
                            [ el [ Font.medium ] (text ("取りに行って読めなかった販路 " ++ String.fromInt (List.length missed)))
                            , el [ Font.color Theme.ink2 ] (text ("　" ++ String.join "、" (List.take 4 missed) ++ more missed))
                            , if List.isEmpty untried then
                                none

                              else
                                el [ Font.color Theme.ink2 ] (text ("　／　取りに行けない販路 " ++ String.fromInt (List.length untried)))
                            ]
                        ]
                }
                :: (if model.reachOpen then
                        [ column [ width fill, paddingEach { top = 2, right = 12, bottom = 14, left = 36 }, spacing Theme.gap.lg ]
                            (List.filterMap identity
                                [ group "ブロックされた（この検索で返った応答）" True blocked
                                , group "ページは取れたが、売り物を読めなかった（読み方がまだ無いか、一覧をJSで描画している）" False unreadable
                                , group "止まっていた・時間切れ・失敗" True failed
                                , group "検索のURLを組み立てられないので、取りに行っていない（入口を自分で開く）" True noUrl
                                , group "前に確かめたときに止まっていた・読めなかったので、取りに行っていない" True recorded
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


{-| 同じ結果の販路の組。理由（その販路で返った結果）を添えるなら、1行に1つずつ並べる
-}
group : String -> Bool -> List Coverage -> Maybe (Element Msg)
group label withWhy rows =
    let
        several =
            List.length (names rows) < List.length rows
    in
    if List.isEmpty rows then
        Nothing

    else
        Just
            (column [ width fill, spacing Theme.gap.sm ]
                [ paragraph [ Font.size Theme.size.xs, Font.color Theme.ink2 ] [ text label ]
                , if withWhy then
                    column [ width fill, spacing 6 ] (List.map (entry several True) rows)

                  else
                    wrappedRow [ width fill, spacing 14 ] (List.map (entry several False) rows)
                ]
            )


{-| 販路1つ（検索1回）。開けるURLがあれば、リンクにする
-}
entry : Bool -> Bool -> Coverage -> Element Msg
entry several withWhy c =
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

        name =
            case List.head c.links of
                Just url ->
                    newTabLink [ Font.color Theme.accent, mouseOver [ Font.color Theme.accentHover ], Border.rounded 4 ]
                        { url = url, label = row [ spacing 3 ] [ text label, Icon.external 13 ] }

                Nothing ->
                    text label
    in
    if withWhy && c.statusText /= "" then
        wrappedRow [ width fill, spacing 8 ]
            [ el [ alignTop ] name
            , paragraph [ Font.color Theme.muted, Font.size Theme.size.xs, spacing 3 ] [ text c.statusText ]
            ]

    else
        name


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
