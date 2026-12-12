port module Ports exposing (searchCancel, searchClosed, searchEvents, searchStart)

{-| /api/search の流れ（1行に1つの JSON）は、static/app.js が受けてここへ渡す。
-}

import Json.Encode exposing (Value)


{-| 計画（Plan の JSON）で検索を始める。前の検索の接続は切る
-}
port searchStart : Value -> Cmd msg


port searchCancel : () -> Cmd msg


{-| 届いた行。画面の描き直し1回ぶんをまとめて受ける
-}
port searchEvents : (List Value -> msg) -> Sub msg


{-| 流れが終わった。途中で切れたなら、その理由
-}
port searchClosed : (Maybe String -> msg) -> Sub msg
