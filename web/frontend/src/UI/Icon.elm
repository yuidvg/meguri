module UI.Icon exposing (check, chevronDown, chevronRight, external, filter, search)

{-| 線の太さをそろえた、自前のアイコン（24×24 の枠、線 1.75）。色は文字の色に従う。
-}

import Element exposing (Element)
import Html.Attributes
import Svg exposing (Svg)
import Svg.Attributes as A


icon : Int -> List (Svg msg) -> Element msg
icon px paths =
    Element.el [ Element.width (Element.px px), Element.height (Element.px px) ]
        (Element.html
            (Svg.svg
                [ A.width (String.fromInt px)
                , A.height (String.fromInt px)
                , A.viewBox "0 0 24 24"
                , A.fill "none"
                , A.stroke "currentColor"
                , A.strokeWidth "1.75"
                , A.strokeLinecap "round"
                , A.strokeLinejoin "round"
                , Html.Attributes.attribute "aria-hidden" "true"
                ]
                paths
            )
        )


search : Int -> Element msg
search px =
    icon px [ Svg.circle [ A.cx "11", A.cy "11", A.r "6.5" ] [], Svg.path [ A.d "M16 16l4.5 4.5" ] [] ]


check : Int -> Element msg
check px =
    icon px [ Svg.path [ A.d "M5 12.5l4.5 4.5L19 7.5" ] [] ]


chevronDown : Int -> Element msg
chevronDown px =
    icon px [ Svg.path [ A.d "M6 9.5l6 6 6-6" ] [] ]


chevronRight : Int -> Element msg
chevronRight px =
    icon px [ Svg.path [ A.d "M9.5 6l6 6-6 6" ] [] ]


external : Int -> Element msg
external px =
    icon px [ Svg.path [ A.d "M14 5h5v5" ] [], Svg.path [ A.d "M19 5l-8 8" ] [], Svg.path [ A.d "M18 14v4a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h4" ] [] ]


filter : Int -> Element msg
filter px =
    icon px [ Svg.path [ A.d "M4 7h16" ] [], Svg.path [ A.d "M7 12h10" ] [], Svg.path [ A.d "M10 17h4" ] [] ]
