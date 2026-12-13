module View.Card exposing (height, skeleton, view)

{-| 売り物1件のカード。どの販路のものも、同じ並び（画像・販路・名前・額・送料・確認）で出す。
額の欄の行の位置をカードの間でそろえて、横に見比べられるようにする。
-}

import Api.Generated as Api exposing (Finding)
import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Format
import Html
import Html.Attributes
import UI.Icon as Icon
import UI.Theme as Theme


imageHeight : Int
imageHeight =
    176


{-| カードの高さ（骨組みと同じにして、届いたときに行がずれないようにする）
-}
height : Int
height =
    imageHeight + 178


view : Int -> Finding -> Element msg
view w x =
    newTabLink [ width (px w), Element.height (px height), alignTop ]
        { url = x.url
        , label =
            column
                [ width fill
                , Element.height fill
                , Background.color Theme.surface
                , Border.width 1
                , Border.color Theme.line
                , Border.rounded Theme.radius
                , clip
                , mouseOver [ Border.color Theme.lineStrong ]
                , htmlAttribute (Html.Attributes.class "card")
                ]
                [ picture x
                , column [ width fill, Element.height fill, paddingXY 12 10, spacing 6 ]
                    [ source x
                    , title x
                    , price x
                    , detail x
                    , el [ alignBottom, width fill ] (checking x)
                    ]
                ]
        }


picture : Finding -> Element msg
picture x =
    el
        [ width fill
        , Element.height (px imageHeight)
        , Background.color Theme.panel
        , alpha
            (if x.frame == Api.Gone then
                0.55

             else
                1
            )
        ]
        (case x.image of
            Just src ->
                html
                    (Html.img
                        [ Html.Attributes.src src
                        , Html.Attributes.alt ""
                        , Html.Attributes.class "thumb"
                        , Html.Attributes.attribute "loading" "lazy"
                        , Html.Attributes.attribute "decoding" "async"
                        , Html.Attributes.attribute "referrerpolicy" "no-referrer"
                        ]
                        []
                    )

            Nothing ->
                el [ centerX, centerY, Font.size Theme.size.xs, Font.color Theme.muted ] (text "画像なし")
        )


source : Finding -> Element msg
source x =
    row [ width fill, spacing 8, Font.size Theme.size.xs ]
        [ el [ Font.color Theme.ink2, Font.medium, width fill, clip ] (text x.siteName)
        , case x.frame of
            Api.Bidding ->
                tag Theme.accentSoft Theme.accent "入札"

            Api.Gone ->
                tag Theme.panel Theme.ink2 "売り切れ"

            Api.Flawed ->
                tag Theme.warnSoft Theme.warn "訳あり"

            Api.Secondhand ->
                none

            Api.BuyNow ->
                none
        ]


tag : Color -> Color -> String -> Element msg
tag bg fg label =
    el [ alignRight, Background.color bg, Font.color fg, Font.medium, paddingXY 6 2, Border.rounded 4 ] (text label)


title : Finding -> Element msg
title x =
    el [ width fill, Element.height (px 38), Font.size Theme.size.sm, Font.color Theme.ink ]
        (html (Html.div [ Html.Attributes.class "clamp2" ] [ Html.text (Maybe.withDefault "（名前を読めなかった）" x.name) ]))


{-| 額の欄。1行目は払う額（分かるなら送料込み）、2行目は内訳か送料の言い方
-}
price : Finding -> Element msg
price x =
    let
        prefix =
            if x.frame == Api.Bidding then
                "現在 "

            else
                ""

        big amount suffix =
            row [ spacing 6 ]
                [ el [ Font.size Theme.size.xl, Font.semiBold, Font.color Theme.ink, Theme.numbers ] (text (prefix ++ Format.yen amount))
                , el [ Font.size Theme.size.xs, Font.color Theme.ink2, alignBottom, moveUp 2 ] (text suffix)
                ]

        small s =
            el [ Font.size Theme.size.xs, Font.color Theme.ink2, Theme.numbers, width fill, clip ] (text s)
    in
    column [ width fill, spacing 3 ]
        ((case ( x.payable, x.priceIncl ) of
            ( Just total, Just incl ) ->
                [ big total "送料込"
                , small
                    (if incl < total then
                        "本体 " ++ Format.yen incl ++ " ＋ " ++ x.shipping

                     else
                        x.shipping
                    )
                ]

            ( Just total, Nothing ) ->
                [ big total "送料込", small x.shipping ]

            ( Nothing, Just incl ) ->
                [ big incl "税込", small x.shipping ]

            ( Nothing, Nothing ) ->
                [ el [ Font.size Theme.size.lg, Font.color Theme.ink2, Element.height (px 24) ] (text "価格を読めなかった")
                , small x.shipping
                ]
         )
            ++ [ earned x ]
        )


{-| 付くポイントと、それを引いた額（実質）。ログインなしの表示なら「参考」と添える。
ポイントが無い売り物でも、行の高さは取る（カードの高さをそろえる）
-}
earned : Finding -> Element msg
earned x =
    let
        line =
            case ( x.points, x.atLeast ) of
                ( Just p, Just n ) ->
                    if p > 0 then
                        "実質 "
                            ++ Format.yen (n - p)
                            ++ "（"
                            ++ Format.grouped p
                            ++ " pt"
                            ++ (if x.pointsSignedIn then
                                    ""

                                else
                                    "・参考"
                               )
                            ++ "）"

                    else
                        ""

                _ ->
                    ""
    in
    el [ Font.size Theme.size.xs, Font.color Theme.ink2, Theme.numbers, width fill, clip, Element.height (px 14) ] (text line)


{-| 状態・売り手。オークションと売り切れは、在庫の言い方（入札数・終了の時刻）を出す
-}
detail : Finding -> Element msg
detail x =
    let
        parts =
            if x.frame == Api.Bidding || x.frame == Api.Gone then
                [ Just x.stock, x.condition ]

            else
                [ x.condition, x.seller ]
    in
    el [ Font.size Theme.size.xs, Font.color Theme.muted, width fill, clip, Element.height (px 16) ]
        (text (String.join "・" (List.filterMap identity parts)))


checking : Finding -> Element msg
checking x =
    let
        line fg mark label =
            row [ spacing 4, Font.size Theme.size.xs, Font.color fg, width fill, clip ] [ mark, text label ]

        note =
            Maybe.withDefault "" (Maybe.map (\n -> "：" ++ n) x.checkingNote)
    in
    case x.checking of
        Api.Confirmed ->
            line Theme.accent (Icon.check 14) "購入ページで確認済"

        Api.Partial ->
            line Theme.warn none ("一部だけ確認" ++ note)

        Api.Waiting ->
            line Theme.ink2 none "購入ページを確認中"

        Api.NotRead ->
            line Theme.muted none "一覧の値"

        Api.Unread ->
            line Theme.muted none ("購入ページを読めなかった" ++ note)


{-| まだ1件も届いていないあいだの骨組み
-}
skeleton : Int -> Element msg
skeleton w =
    column
        [ width (px w)
        , Element.height (px height)
        , Border.width 1
        , Border.color Theme.line
        , Border.rounded Theme.radius
        , clip
        ]
        [ el [ width fill, Element.height (px imageHeight), Background.color Theme.panel ] none
        , column [ width fill, paddingXY 12 12, spacing 10 ]
            [ bar 72 10, bar 160 12, bar 96 20, bar 120 10 ]
        ]


bar : Int -> Int -> Element msg
bar w h =
    el [ width (maximum w fill), Element.height (px h), Background.color Theme.panel, Border.rounded 4 ] none
