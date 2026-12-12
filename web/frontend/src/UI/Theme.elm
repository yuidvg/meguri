module UI.Theme exposing (accent, accentHover, accentSoft, danger, dangerSoft, family, gap, ink, ink2, line, lineStrong, muted, numbers, panel, radius, size, surface, warn, warnSoft)

{-| 色・文字・間隔。画面のほかの場所に、色や大きさの数字を直接書かない。

白い面と、絞り込みの欄のための少し冷たい灰色の面。差し色は青1つで、
主な操作・選んでいる状態・「購入ページで確認済」の印にだけ使う。

-}

import Element exposing (Attribute, Color, rgb255)
import Element.Font as Font


ink : Color
ink =
    rgb255 20 24 31


ink2 : Color
ink2 =
    rgb255 67 77 92


muted : Color
muted =
    rgb255 93 102 117


line : Color
line =
    rgb255 226 229 235


lineStrong : Color
lineStrong =
    rgb255 176 184 197


surface : Color
surface =
    rgb255 255 255 255


panel : Color
panel =
    rgb255 245 246 249


accent : Color
accent =
    rgb255 29 79 215


accentHover : Color
accentHover =
    rgb255 22 62 176


accentSoft : Color
accentSoft =
    rgb255 233 240 254


warn : Color
warn =
    rgb255 130 78 0


warnSoft : Color
warnSoft =
    rgb255 255 245 222


danger : Color
danger =
    rgb255 176 32 22


dangerSoft : Color
dangerSoft =
    rgb255 254 239 237


family : Attribute msg
family =
    Font.family
        [ Font.typeface "system-ui"
        , Font.typeface "Hiragino Sans"
        , Font.typeface "Noto Sans JP"
        , Font.typeface "Yu Gothic UI"
        , Font.sansSerif
        ]


{-| 桁のそろう数字（額・件数）
-}
numbers : Attribute msg
numbers =
    Font.variant Font.tabularNumbers


size : { xs : Int, sm : Int, md : Int, lg : Int, xl : Int }
size =
    { xs = 12, sm = 13, md = 14, lg = 16, xl = 20 }


gap : { xs : Int, sm : Int, md : Int, lg : Int, xl : Int }
gap =
    { xs = 4, sm = 8, md = 12, lg = 20, xl = 32 }


radius : Int
radius =
    10
