module View.Saved exposing (banner, control, list)

{-| 保存した検索の結果：保存するボタン、開いているときの帯、最初の画面の一覧。

保存したものは、保存した時点の値。開いても探し直さない。

-}

import Api.Generated exposing (SavedMeta)
import Dict
import Element exposing (..)
import Element.Background as Background
import Element.Border as Border
import Element.Font as Font
import Element.Region as Region
import Format
import Model exposing (Keeping(..), Model, Msg(..), Phase(..))
import UI.Button as Button
import UI.Theme as Theme


{-| 保存した時刻（JST の ISO 8601）を、分まで
-}
at : String -> String
at stamp =
    String.replace "T" " " (String.left 16 stamp)


{-| いま出ている結果を保存する。探している途中は出さない（届ききっていないものを保存させない）
-}
control : Model -> Element Msg
control model =
    let
        ended =
            case model.phase of
                Complete ->
                    True

                Halted ->
                    True

                Broke _ ->
                    True

                _ ->
                    False
    in
    if model.opened /= Nothing || not ended || Dict.isEmpty model.findings then
        none

    else
        case model.keeping of
            NotKept ->
                Button.quiet "保存" SavePressed

            Keeping ->
                el [ Font.color Theme.ink2, paddingXY 0 7 ] (text "保存している…")

            Kept m ->
                link [ Font.color Theme.accent, paddingXY 0 7, Border.rounded 4 ]
                    { url = "/?saved=" ++ m.id, label = text "保存した（開く）" }

            KeepFailed why ->
                row [ spacing 8 ] [ el [ Font.color Theme.danger ] (text why), Button.quiet "もう一度保存" SavePressed ]


{-| 保存した結果を開いているときの帯
-}
banner : Model -> Element Msg
banner model =
    case model.opened of
        Nothing ->
            none

        Just m ->
            wrappedRow
                [ width fill
                , spacing 12
                , paddingXY 12 8
                , Background.color Theme.warnSoft
                , Border.rounded Theme.radius
                , Font.size Theme.size.sm
                ]
                [ paragraph [ width fill, spacing 4, Font.color Theme.warn ]
                    [ text ("保存した結果（" ++ at m.savedAt ++ " に保存）。額と在庫は、その時点のもの。") ]
                , row [ spacing 12, alignRight ]
                    (Button.quiet "いま探し直す" SearchAgain :: forget model m)
                ]


{-| 消す。押すと、もう一度確かめる（消したら戻せない）
-}
forget : Model -> SavedMeta -> List (Element Msg)
forget model m =
    if model.forgetting == Just m.id then
        [ el [ Font.color Theme.ink2 ] (text "消すと戻せない")
        , Button.textual Theme.danger "消す" (ForgetConfirmed m.id)
        , Button.textual Theme.ink2 "やめる" ForgetCancelled
        ]

    else
        [ Button.textual Theme.ink2 "削除" (ForgetAsked m.id) ]


{-| 最初の画面に出す、保存した検索の一覧（新しい順）
-}
list : Model -> Element Msg
list model =
    if List.isEmpty model.saved && model.savedProblem == Nothing then
        none

    else
        column [ width fill, spacing Theme.gap.sm ]
            (el [ Font.size Theme.size.sm, Font.color Theme.muted, Region.heading 2 ] (text "保存した検索")
                :: (case model.savedProblem of
                        Just why ->
                            el [ Font.size Theme.size.sm, Font.color Theme.danger ] (text why)

                        Nothing ->
                            none
                   )
                :: List.map (entry model) model.saved
            )


entry : Model -> SavedMeta -> Element Msg
entry model m =
    let
        facts =
            String.join "・"
                (List.filterMap identity
                    [ Just (at m.savedAt)
                    , Just (String.fromInt m.count ++ " 件")
                    , Maybe.map (\n -> "最安 " ++ Format.yen n) m.cheapest
                    ]
                )
    in
    wrappedRow
        [ width fill
        , spacing 12
        , paddingXY 12 10
        , Border.width 1
        , Border.color Theme.line
        , Border.rounded Theme.radius
        ]
        [ column [ width fill, spacing 4 ]
            [ link [ Font.color Theme.accent, Border.rounded 4 ]
                { url = "/?saved=" ++ m.id, label = paragraph [ spacing 4 ] [ text m.asked ] }
            , el [ Font.size Theme.size.xs, Font.color Theme.muted, Theme.numbers ] (text facts)
            ]
        , row [ spacing 12, alignRight, Font.size Theme.size.sm ] (forget model m)
        ]
