module View.Filters exposing (box, view)

{-| 絞り込みの欄：販路（区分ごと）・種類・確認・価格。数は、絞り込む前の件数。
-}

import Api.Generated exposing (Finding, Frame)
import Dict exposing (Dict)
import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Element.Input as Input
import Html.Attributes
import Model exposing (Filters, Model, Msg(..))
import Set
import UI.Icon as Icon
import UI.Theme as Theme


view : Model -> Element Msg
view model =
    let
        all =
            Dict.values model.findings
    in
    column [ width fill, spacing Theme.gap.lg, Font.size Theme.size.sm, Font.color Theme.ink ]
        [ section "種類" (List.map (frameRow model.filters all) Model.frames)
        , section "確認" (List.map (seenRow model.filters all) Model.seens)
        , priceSection model.filters
        , sites model.filters all
        ]


section : String -> List (Element Msg) -> Element Msg
section label rows =
    column [ width fill, spacing Theme.gap.sm ] (heading label :: rows)


heading : String -> Element Msg
heading label =
    el [ Font.semiBold, Font.size Theme.size.sm, Font.color Theme.ink ] (text label)


frameRow : Filters -> List Finding -> ( Frame, String ) -> Element Msg
frameRow f all ( frame, label ) =
    let
        key =
            Model.frameKey frame
    in
    check
        { on = not (Set.member key f.framesOff)
        , label = label
        , count = List.length (List.filter (\x -> x.frame == frame) all)
        , toMsg = FrameToggled key
        }


seenRow : Filters -> List Finding -> ( String, String ) -> Element Msg
seenRow f all ( key, label ) =
    check
        { on = not (Set.member key f.seensOff)
        , label = label
        , count = List.length (List.filter (\x -> Model.seenKey x.checking == key) all)
        , toMsg = SeenToggled key
        }


priceSection : Filters -> Element Msg
priceSection f =
    column [ width fill, spacing Theme.gap.sm ]
        [ heading "価格"
        , row [ width fill, spacing 6 ]
            [ amount "下限" f.priceMin PriceMinChanged
            , el [ Font.color Theme.muted ] (text "〜")
            , amount "上限" f.priceMax PriceMaxChanged
            ]
        , paragraph [ Font.size Theme.size.xs, Font.color Theme.muted, spacing 4 ]
            [ text "送料込みの額で比べる。送料が分からないものは、価格で比べる。" ]
        ]


amount : String -> String -> (String -> Msg) -> Element Msg
amount label value toMsg =
    Input.text
        [ width fill
        , paddingXY 8 7
        , Font.size Theme.size.sm
        , Theme.numbers
        , Background.color Theme.surface
        , Border.width 1
        , Border.color Theme.lineStrong
        , Border.rounded 6
        , htmlAttribute (Html.Attributes.attribute "inputmode" "numeric")
        ]
        { onChange = toMsg
        , text = value
        , placeholder = Just (Input.placeholder [ Font.color Theme.muted ] (text ("¥ " ++ label)))
        , label = Input.labelHidden ("価格の" ++ label)
        }


sites : Filters -> List Finding -> Element Msg
sites f all =
    let
        counts : Dict String { name : String, category : String, count : Int }
        counts =
            List.foldl
                (\x ->
                    Dict.update x.site
                        (\m ->
                            case m of
                                Just v ->
                                    Just { v | count = v.count + 1 }

                                Nothing ->
                                    Just { name = x.siteName, category = x.category, count = 1 }
                        )
                )
                Dict.empty
                all

        categories =
            Dict.values counts |> List.map .category |> Set.fromList |> Set.toList

        group category =
            column [ width fill, spacing Theme.gap.sm ]
                (el [ Font.size Theme.size.xs, Font.color Theme.muted, paddingEach { top = 4, right = 0, bottom = 0, left = 0 } ] (text category)
                    :: (Dict.toList counts
                            |> List.filter (\( _, v ) -> v.category == category)
                            |> List.sortBy (\( _, v ) -> negate v.count)
                            |> List.map
                                (\( site, v ) ->
                                    check
                                        { on = Model.siteOn f site
                                        , label = v.name
                                        , count = v.count
                                        , toMsg = SiteToggled site
                                        }
                                )
                       )
                )
    in
    column [ width fill, spacing Theme.gap.sm ]
        (row [ width fill ]
            [ heading "販路"
            , row [ alignRight, spacing 10, Font.size Theme.size.xs ]
                [ textButton "すべて選ぶ" (SitesAll True)
                , textButton "すべて外す" (SitesAll False)
                ]
            ]
            :: (if Dict.isEmpty counts then
                    [ el [ Font.size Theme.size.xs, Font.color Theme.muted ] (text "結果が届くと、販路ごとの件数が出る。") ]

                else
                    List.map group categories
               )
        )


textButton : String -> Msg -> Element Msg
textButton label msg =
    Input.button [ Font.color Theme.accent, mouseOver [ Font.color Theme.accentHover ], Border.rounded 4 ]
        { onPress = Just msg, label = text label }


check : { on : Bool, label : String, count : Int, toMsg : Bool -> Msg } -> Element Msg
check c =
    Input.checkbox [ width fill, spacing 8 ]
        { onChange = c.toMsg
        , icon = box
        , checked = c.on
        , label =
            Input.labelRight [ width fill ]
                (row [ width fill, spacing 8 ]
                    [ paragraph [ width fill, spacing 3 ] [ text c.label ]
                    , el [ alignRight, alignTop, Font.color Theme.muted, Font.size Theme.size.xs, Theme.numbers ] (text (String.fromInt c.count))
                    ]
                )
        }


box : Bool -> Element msg
box on =
    el
        [ width (px 16)
        , height (px 16)
        , alignTop
        , Border.rounded 4
        , Border.width 1
        , Border.color
            (if on then
                Theme.accent

             else
                Theme.lineStrong
            )
        , Background.color
            (if on then
                Theme.accent

             else
                Theme.surface
            )
        , Font.color Theme.surface
        ]
        (if on then
            el [ centerX, centerY ] (Icon.check 12)

         else
            none
        )
