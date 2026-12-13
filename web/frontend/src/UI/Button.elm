module UI.Button exposing (quiet, quietStyle, textual)

{-| ボタンの形。主な操作（探す）のほかは、ここの2つ。
-}

import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Element.Input as Input
import UI.Theme as Theme


quietStyle : List (Attribute msg)
quietStyle =
    [ paddingXY 10 6
    , Border.width 1
    , Border.color Theme.lineStrong
    , Border.rounded 6
    , Background.color Theme.surface
    , mouseOver [ Background.color Theme.panel ]
    ]


{-| 枠だけのボタン
-}
quiet : String -> msg -> Element msg
quiet label msg =
    Input.button (quietStyle ++ [ Font.color Theme.ink ]) { onPress = Just msg, label = text label }


{-| 文字だけのボタン（色で、押せると分かる）
-}
textual : Color -> String -> msg -> Element msg
textual color label msg =
    Input.button [ Font.color color, Border.rounded 4, mouseOver [ alpha 0.75 ] ] { onPress = Just msg, label = text label }
