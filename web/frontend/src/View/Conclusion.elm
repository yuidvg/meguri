module View.Conclusion exposing (view)

{-| 結論：どれを買うのがよいか。検索が終わったあと、いま見せている売り物から書く。
文の中で売り物に触れた所は、その売り物の小さなカード（画像・販路・名前・額）にする。
-}

import Api.Generated as Api exposing (Finding)
import Dict
import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Element.Input as Input
import Element.Region as Region
import Format
import Html
import Html.Attributes
import Model exposing (Concluding(..), Model, Msg(..), Phase(..))
import UI.Theme as Theme


view : Model -> Element Msg
view model =
    case model.conclusion of
        NotAsked ->
            -- 途中で止めた・切れた検索でも、届いた分から頼める
            if ended model.phase && not (Dict.isEmpty model.findings) then
                panel [ row [ width fill, spacing 12 ] [ heading, el [ alignRight ] (again "いま出ている売り物から結論を書く") ] ]

            else
                none

        Writing ->
            panel [ row [ spacing 12 ] [ heading, el [ Font.color Theme.ink2, Font.size Theme.size.sm ] (text "書いている…") ] ]

        NotWritten why ->
            panel
                [ row [ width fill, spacing 12 ] [ heading, el [ alignRight ] (again "もう一度頼む") ]
                , paragraph [ Font.color Theme.ink2, Font.size Theme.size.sm, spacing 6 ] [ text why ]
                ]

        Written c ->
            panel
                (row [ width fill, spacing 12 ] [ heading, el [ alignRight ] (again "いまの絞り込みで書き直す") ]
                    :: List.map (block model) c.paragraphs
                    ++ [ paragraph [ Font.color Theme.muted, Font.size Theme.size.xs, spacing 4 ]
                            [ text (Maybe.withDefault "" (Maybe.map (\by -> "書いたモデル：" ++ by ++ "。") c.by) ++ "額と在庫は、カードと購入ページで確かめる。") ]
                       ]
                )


{-| 検索が終わっているか（終わった・止めた・途中で切れた）
-}
ended : Phase -> Bool
ended phase =
    case phase of
        Complete ->
            True

        Halted ->
            True

        Broke _ ->
            True

        _ ->
            False


heading : Element msg
heading =
    el [ Font.medium, Region.heading 2 ] (text "結論")


panel : List (Element Msg) -> Element Msg
panel children =
    column
        [ width fill
        , paddingXY 16 14
        , spacing Theme.gap.md
        , Border.width 1
        , Border.color Theme.line
        , Border.rounded Theme.radius
        ]
        children


again : String -> Element Msg
again label =
    Input.button
        [ Font.size Theme.size.xs, Font.color Theme.accent, mouseOver [ Font.color Theme.accentHover ], Border.rounded 4 ]
        { onPress = Just ConclusionAsked, label = text label }


{-| 段落1つ：文と、その段落で触れた売り物のカード
-}
block : Model -> List Api.Part -> Element Msg
block model parts =
    let
        found url =
            Dict.get url model.findings

        mentioned =
            List.foldr
                (\p acc ->
                    case p of
                        Api.Mention url ->
                            case found url of
                                Just x ->
                                    if List.any (\y -> y.url == x.url) acc then
                                        acc

                                    else
                                        x :: acc

                                Nothing ->
                                    acc

                        Api.Say _ ->
                            acc
                )
                []
                parts

        inline p =
            case p of
                Api.Say t ->
                    text t

                Api.Mention url ->
                    case found url of
                        Just x ->
                            newTabLink [ Font.color Theme.accent, Font.medium, mouseOver [ Font.color Theme.accentHover ], Border.rounded 4 ]
                                { url = x.url, label = text (x.siteName ++ amount x) }

                        Nothing ->
                            none
    in
    column [ width fill, spacing Theme.gap.sm ]
        [ paragraph [ width (maximum 820 fill), spacing 8 ] (List.map inline parts)
        , if List.isEmpty mentioned then
            none

          else
            wrappedRow [ width fill, spacing 10 ] (List.map card mentioned)
        ]


amount : Finding -> String
amount x =
    case x.atLeast of
        Just n ->
            "（" ++ Format.yen n ++ "）"

        Nothing ->
            ""


{-| 売り物の小さなカード。押すと、購入ページを別のタブで開く
-}
card : Finding -> Element Msg
card x =
    newTabLink [ width (px 300), Border.rounded Theme.radius ]
        { url = x.url
        , label =
            row
                [ width fill
                , spacing 10
                , padding 8
                , Background.color Theme.surface
                , Border.width 1
                , Border.color Theme.line
                , Border.rounded Theme.radius
                , mouseOver [ Border.color Theme.lineStrong ]
                ]
                [ el [ width (px 64), height (px 64), Background.color Theme.panel, Border.rounded 6, clip ]
                    (case x.image of
                        Just src ->
                            html
                                (Html.img
                                    [ Html.Attributes.src src
                                    , Html.Attributes.alt ""
                                    , Html.Attributes.class "thumb-sm"
                                    , Html.Attributes.attribute "loading" "lazy"
                                    , Html.Attributes.attribute "referrerpolicy" "no-referrer"
                                    ]
                                    []
                                )

                        Nothing ->
                            none
                    )
                , column [ width fill, spacing 4, clip ]
                    [ el [ Font.size Theme.size.xs, Font.color Theme.ink2, Font.medium, width fill, clip ] (text x.siteName)
                    , el [ Font.size Theme.size.sm, width fill, clip ] (text (Maybe.withDefault "（名前を読めなかった）" x.name))
                    , row [ spacing 8, Theme.numbers ]
                        [ el [ Font.semiBold ]
                            (text
                                (case ( x.payable, x.priceIncl ) of
                                    ( Just total, _ ) ->
                                        Format.yen total

                                    ( Nothing, Just incl ) ->
                                        Format.yen incl

                                    ( Nothing, Nothing ) ->
                                        "価格を読めなかった"
                                )
                            )
                        , el [ Font.size Theme.size.xs, Font.color Theme.ink2 ]
                            (text
                                (case ( x.payable, x.checking ) of
                                    ( Just _, Api.Confirmed ) ->
                                        "送料込・確認済"

                                    ( Just _, _ ) ->
                                        "送料込"

                                    ( Nothing, Api.Confirmed ) ->
                                        "確認済"

                                    ( Nothing, _ ) ->
                                        x.shipping
                                )
                            )
                        ]
                    ]
                ]
        }
