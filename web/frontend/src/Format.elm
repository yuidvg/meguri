module Format exposing (grouped, toAmount, yen)

{-| 額の書き方と読み方。
-}


yen : Int -> String
yen n =
    "¥" ++ group (String.fromInt (abs n))


{-| 3桁ごとに区切った数
-}
grouped : Int -> String
grouped n =
    group (String.fromInt (abs n))


group : String -> String
group s =
    if String.length s <= 3 then
        s

    else
        group (String.dropRight 3 s) ++ "," ++ String.right 3 s


{-| 入力欄の文字から、円の整数を読む。数字（全角も）のほかに許すのは、区切りのカンマ・空白・頭の ¥・末尾の「円」だけ。
「3万」のように、ほかの文字があれば読まない（3円と読んで、黙って絞り込まない）
-}
toAmount : String -> Maybe Int
toAmount s =
    let
        rest =
            String.map halfWidth s
                |> String.filter (\c -> not (List.member c [ ',', '，', '、', ' ', '\u{3000}', '¥', '￥', '円' ]))
    in
    if rest /= "" && String.all Char.isDigit rest then
        String.toInt rest

    else
        Nothing


halfWidth : Char -> Char
halfWidth c =
    let
        code =
            Char.toCode c
    in
    if code >= 0xFF10 && code <= 0xFF19 then
        Char.fromCode (code - 0xFEE0)

    else
        c
