# 自動アクセス制限（anti-bot）への当たり方

meguri は HTTP で検索結果と個別ページを取る。そのままだと 403・Access Denied・ボット確認のページで止まる販路を、**サイトの決まりに合わせて Chrome と同じ身なり・指紋で取る**ようにした記録。ここには、何に対して何が効いたか、効かなかったかを、確かめた日つきでまとめる。

方針は変えない：CAPTCHA は解かない、ボット確認のページを回避しようともしない、ログインもしない。やるのは、ブラウザと同じ要求を出すことまで。

## 何に対して、何をしているか

制限はふつう、いくつかの層で重なっている。meguri が当たる層と、その応答は次の通り。

| 相手の層 | 何を見ているか | meguri の応答 | 効いた販路 |
|---|---|---|---|
| User-Agent の欄 | 「身なりのないクライアント」か | **Chrome 136 と同じ UA を名乗る**（`userAgent`） | cado・買取王国（素のUAで 403／Turnstile。Chrome 136 なら 200） |
| TLS・HTTP の指紋 | JA3・H2 SETTINGS などが、名乗ったブラウザと一致するか（Akamai・Cloudflare が見る） | **Chrome 136 相当の指紋を持つ curl-impersonate をサブプロセスで動かす**（`impOnce`）。カタログで `impersonate` を立てた販路だけ | ノジマオンライン・モノタロウ・geo の一覧・デジマート、francfranc・unico・ワンダーレックス |
| 検索結果が HTML に無い | JS で描画されるので、取った HTML にはおすすめの枠しか無い | **検索を POST で送る**。Shopify なら Storefront GraphQL（カタログの `searchPost`、`PostSpec`） | francfranc・unico・ワンダーレックス |
| ときどきの 403／429 | 同じ指紋でも混んでいると出る（ノジマオンライン） | **2秒・4秒・8秒と置いて3回まで取り直す**（`impFetch`）。取り直しても同じなら、ブロックとして返す | ノジマオンライン |
| bm-verify（Akamai の個別ページ） | ページは JavaScript の自動確認を待たせて、通過cookie を持たせようとする（geo の個別ページ） | **待ちページは「停止」として返す**（`classify`）。ページに書いてあった確認URLをたどっても 403 になることを 2026-11-26 に確かめたので、通過は諦める。一覧だけ読む | geo（一覧だけ） |
| レート制限（429 など） | 同じホストへの打ちすぎ | **同じホストへは同時に1本・間隔2秒以上**。取り終わってから2秒ロックを持ち続けて、前の取得の時刻をどこにも書かない。ほかの meguri のプロセスとも flock で分け合う（`takeTurn`） | 全販路 |

ブロックされたら、その事実をそのまま返す（根拠＝状態コードかページの目印、ページの題、Server・Retry-After のヘッダ、取った時刻、URL）。そのホストへのあとの検索は取りに行かない。

## どこで決まっているか

| 決まり | 場所 |
|---|---|
| 指紋で取る販路（`impersonate`）・POST で検索する販路（`searchPost`・`PostSpec`） | `engine/src/Meguri/Catalog.hs`（サイトごとの定義） |
| Chrome 136 相当の指紋（`impName`）・UA（`userAgent`）・取り直し・bm-verify の分類・curl のサブプロセス | `engine/src/Meguri/Fetch/Http.hs`（`impOnce`・`impFetch`・`impHeaders`・`classify`） |
| 検索URLに `{q}` が無く POST の本文に `{q}` が入る販路 | `Meguri.List` の `load` が `searchReq`（`Http`）で組み立てる。個別ページは `readItem` が `pageFor`（`Item`）で組み立てる |
| Storefront GraphQL の一覧の読み取り（応答の JSON → 候補） | `engine/src/Meguri/Site/Shopify.hs` |

アダプタを足す手順・注意（0件のページにもおすすめを並べるサイト、難読化クラス名、など）は `AGENTS.md` の「アダプタを足すとき」。

## curl-impersonate の実行ファイル

`impOnce` は、次の順で選ぶ。

1. 環境変数 `MEGURI_IMPERSONATE_BIN`（curl_chrome136 相当の実行ファイルの置き場所）
2. `PATH` の `curl_chrome136`
3. meguri の実行ファイルと同じ場所の `curl_chrome136`

見つからなければ、その取得は「curl-impersonate が見つからない」と失敗として返す（ページを取らない）。

nix の包み（`packages.default`）は、`symlinkJoin` で meguri と curl-impersonate を同じ `bin` に入れている。ただし symlink のままだと、実行時の自分の場所（`getExecutablePath`）が先のパッケージの `bin` に飛んで、その横の `curl_chrome136` が見つからなくなるので、`postBuild` で meguri の中身をコピーして置いている。`nix develop` のシェルには `pkgs.curl-impersonate` が入っている（PATH から選ばれる）。

プロキシは `MEGURI_PROXY`。指紋で取る販路の curl にだけ `-x` で渡る。

## 2026-11-24〜26 に確かめたこと

- **指紋の組み合わせ**：curl-impersonate 2.1.1 で、`chrome136`・`chrome145`・`chrome150`・`firefox144`・`edge99`・`chrome124` → 200。`chrome131`・`chrome133a`・`chrome142`・`chrome146`・`firefox135`・`firefox147` → 403。`safari*` → Akamai の JavaScript へ飛ばされる。**既定は `chrome136`**（2026-11-24 に 403 が出ていた販路で確かめた）。
- **素のUA（`meguri/<版>` と名乗る）で 403 が出た販路**：ノジマオンライン・モノタロウ・geo・デジマート（Akamai・Cloudflare）、cado・買取王国・francfranc・unico・ワンダーレックス（素のUAでは 403／Turnstile。Chrome 136 なら 200）。いずれも Chrome 136 相当の指紋で 200 を返す（2026-11-26 に `meguri check` で検索1回・個別1件を当てて、段のとおり 8/9。残る geo の個別は bm-verify の待ちページ）。
- **ノジマオンラインの 403 は一過性**：同じURLでも 403 が続いてから 200 に変わることがある。cookie を保存しなくても（毎回新しい取り引きでも）200 が通るので、cookie の保持は入れていない（`search` の結果は `Request` とそのときのサイトの中身だけで決まる、という作りを崩さないため）。
- **bm-verify の待ちページ（geo の個別ページ）**：200 で返ってくるが、中身は `meta http-equiv="refresh"` で自分のURLに `?bm-verify=<token>` を付け直した一瞬のページ。そのURLをたどっても（cookie を持たせていても）403 だった。JavaScript の自動確認を待たないと通らないので、meguri は「停止」として返して、値は人とエージェントがブラウザで確かめる。

## 効かなかったもの（ブラウザの段のまま）

| 販路 | 見えたもの（2026-11-24） | meguri の段 |
|---|---|---|
| dショッピング | JavaScript の sensor を待つ Access Denied（Chrome の指紋でも同じ） | 通常のブラウザ要 |
| 2nd STREET | Akamai。一覧は `_abck` の自動確認を待つ | 同 |
| mapcamera | Akamai `_abck`（JS で通過cookie を作る） | 同 |
| eBay | 403（Cloudflare。ログインなしのBot判定） | 同 |

ほかに、BOT確認や CAPTCHA を解く、ログインする、cookie を使い回してログイン済みの状態を作る、という手は取らない。ページのHTMLを手で保存して読み込む機能（`search --page`・`item --html`）は、2026-11-23 に減らした。

## まだ無い選択肢

- **公式API**（Yahoo!ショッピング 商品検索 v3 など。鍵は環境変数。`AGENTS.md` の Phase 0 の表）。
- **meguri がブラウザを動かす**（ヘッドレス。JSで描画される検索も読める。指示書の Phase 2。任意）。agent-browser 0.38.2 で、JSで描画される検索（LOHACO・au PAY・コストコ・ソフマップ・IKEA）の商品リンクを拾えたことは 2026-11-20 に確かめている。
- **プロキシの固定**（`MEGURI_PROXY` は通すだけ。回線ごとの当たり外れの管理はしない）。

## この文書の手入れ

ここに書く内容は、確かめた日と、確かめた方法（何を当てて何が返ったか）を添える。決まった手順ではない（`Catalog.hs` の `hints` と同じ約束）。新しい販路を当てたら、「確かめたこと」か「効かなかったもの」に足す。