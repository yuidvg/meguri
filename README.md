# meguri

探している物について、買える候補を各サイトから集め、購入ページまで開いて確かめた結果を返す CLI と、ブラウザの画面（meguri web）。価格・送料・支払額・在庫・状態・販売者・購入の入口と、そのページを確かめた時刻が、1件ずつ構造化されて返る。どのサイトを当たって何が出たか（どこまで探したか）も一緒に出す。

買わず、ログインせず、カートにも入れない。同じ品かどうか、どれを選ぶかは、人（かエージェント）が決める。その判断は条件として書くか、判定モデル jev や外のコマンドに任せるかして、何個でも渡せる。

## すぐ試す

Apple Silicon の Mac か Linux に Nix（flakes が有効なもの）があれば、入れずに1行で走らせられる。

```bash
nix run github:yuidvg/meguri -- search "WH-1000XM5" --min-price 12000 --has XM5
```

- master に入ったものは、CI がビルドして [meguri.cachix.org](https://meguri.cachix.org) に置いている。初回に `extra-substituters` などを使うか聞かれたら、`y` と答える（ずっと信用するかも `y`）。ビルドせずに取ってくるだけになる。下の「キャッシュを使う」も見る。
- 検索そのものは1分ほどで返る。
- flakes を有効にしていない Nix なら、`nix` のすぐ後ろに `--extra-experimental-features 'nix-command flakes'` を足す。Nix が無ければ、[nixos.org の手順](https://nixos.org/download/)で入れる。
- Intel の Mac 向けのビルドは無い。Linux は aarch64 でビルドとテストが通ることを確かめた。x86_64 では確かめていない。

## ブラウザで使う（meguri web）

探す物を、ふだんの言葉で検索窓に入れる画面。文を検索の計画（検索語・新品か中古か・価格の幅・名前に含む語）に直し、全部の販路を当たって、届いた売り物を同じ形のカードで、払う額の安い順に並べる。

```bash
nix run github:yuidvg/meguri#web
```

`http://127.0.0.1:8790/` を開く。

- 結果は、一覧が取れた販路から順に出る。安い候補は購入ページまで開いて確かめ、確かめられたものに「購入ページで確認済」の印が付く。
- 左の欄で、販路・種類（新品・即決、中古、訳あり、オークション、売り切れ）・確認の状態・価格で絞り込める。オークションと売り切れは、初めは外してある。
- 一番上に結論（本命と次点）が出る。検索が終わったあと、見つかった売り物からモデルが書く。文の中の売り物は、小さなカードで出る。
- 検索が終わると「保存」を押せる。保存した結果は、最初の画面の一覧から開ける（その時点の値のまま。探し直さない）。サーバのフォルダに置くので、どの端末からも見える。ログインは無い。
- 売り物にポイントが付くなら、カードに「実質」（払う額からポイントを引いた額）とポイントを出す。ログインなしの表示なら「参考」と添える。「実質の安い順」に並べ替えられる。
- 取りに行って読めなかった販路は、その検索で返った結果（ブロック・売り物を読めなかった・失敗）と、検索結果のページへのリンクつきで出る。
- 文の解釈と結論には OpenRouter のモデルを使う（既定は `openai/gpt-6-luna`）。`OPENROUTER_API_KEY` が無ければ、文をそのまま検索語にして探し、結論は書かない。

| 設定 | 意味 |
|---|---|
| `--host`・`--port` | 待ち受けるアドレスとポート。既定は `127.0.0.1` と `8790` |
| `OPENROUTER_API_KEY` | 文の解釈と結論に使う鍵（jev と同じもの） |
| `MEGURI_PLAN_MODEL` | 文の解釈と結論に使うモデル |
| `--saved`・`MEGURI_WEB_SAVED` | 保存した検索の結果を置くフォルダ。既定は `~/.local/share/meguri/saved` |
| `MEGURI_PREF` | 配送先の都道府県。送料を計算できるサイトで、送料を入れる |
| `MEGURI_COOKIES` | ログインした状態で読むための Cookie のファイル（下の「ログインした状態で読む」） |

ログインの仕組みは無い。自分の機械か、自分だけが入れるネットワーク（Tailscale など）の中で使う。ほかの機械から開くなら、`--host` にそのネットワークのアドレスを渡す。作りと、モデルを選んだ経緯は [docs/web.md](docs/web.md) にある。

## 入れる

### nix-darwin を使っている場合

システムの flake に、入力を1つと、パッケージを1つ足す。

```nix
{
  inputs = {
    # …いまの入力…
    meguri.url = "github:yuidvg/meguri";
  };

  outputs = inputs@{ nix-darwin, ... }: {
    darwinConfigurations."<ホスト名>" = nix-darwin.lib.darwinSystem {
      modules = [
        # …いまのモジュール…
        ({ pkgs, ... }: {
          environment.systemPackages = [ inputs.meguri.packages.${pkgs.stdenv.hostPlatform.system}.default ];
        })
      ];
    };
  };
}
```

```bash
sudo darwin-rebuild switch --flake .#<ホスト名>
```

- `meguri.inputs.nixpkgs.follows` は付けない。meguri は自分の flake.lock の nixpkgs でビルドとテストを確かめている。
- home-manager で入れるなら、同じものを `home.packages` に入れる。
- 新しいバージョンにするときは、`nix flake update meguri` のあと、もう一度切り替える。

### それ以外

```bash
nix profile add github:yuidvg/meguri
```

- 新しいバージョンにするときは `nix profile upgrade meguri`、消すときは `nix profile remove meguri`。
- `nix profile add` が無い古い Nix では、`nix profile install` と書く。

### キャッシュを使う

CI がビルドしたものを [meguri.cachix.org](https://meguri.cachix.org) に置いている。使えば手元ではビルドしない。使えないときは、手元でビルドする（結果は同じ）。push の直後は、CI が終わるまでキャッシュに無い。

自分が trusted user かどうかは、`nix store info` の `Trusted:` で分かる（`1` なら trusted user）。

- **trusted user の Nix で `nix run`・`nix profile add` するとき**：flake の `nixConfig` が申告するので、初回に聞かれたら `y` と答えるだけ（答えは `~/.local/share/nix/trusted-settings.json` に残る）。聞かれたくなければ `--accept-flake-config` を付ける。
- **trusted user でないとき**：Nix は、flake が申告したキャッシュを、root が許したものしか使わない。root で `/etc/nix/nix.conf` に足して、nix-daemon を再起動する。

  ```
  extra-trusted-substituters = https://meguri.cachix.org
  extra-trusted-public-keys = meguri.cachix.org-1:POuG+8PtwL8jl33h8o645dGOBU1g17w7iGa9EL1nid0=
  ```

- **nix-darwin の入力として入れるとき**：入力の flake の `nixConfig` は効かない。システムの設定に足す。

  ```nix
  nix.settings = {
    extra-substituters = [ "https://meguri.cachix.org" ];
    extra-trusted-public-keys = [ "meguri.cachix.org-1:POuG+8PtwL8jl33h8o645dGOBU1g17w7iGa9EL1nid0=" ];
  };
  ```

以下では `meguri` と書く。

## search：何を → どこを → 結果

`search` の形は「何を探すか → どこを探すか → 結果」。1回の呼び出しで、個別ページ（購入ページ）を読むところまで済ませて返す。結果は渡した入力だけで決まる。前に走らせた結果を読んで続きに使うことはない。

| 入力 | 中身 | オプション |
|---|---|---|
| 何を | 検索語と、見つけた売り物のうち「探している物」と認める選び方 | `語...`・`--min-price`・`--max-price`・`--has`・`--not`・`--judge`・`--judge-cmd` |
| どこを | 当たる販路の選び方、新品・中古、名指しのページ | `--only`・`--skip`・`--category`・`--judge-channel`・`--judge-channel-cmd`・`--market`・`--url` |
| どこまで | 個別ページを読む数と、かける時間 | `--read`・`--time` |

選び方は**条件**と**判定**でできている。条件は1件ごとに決まる（価格・商品名・販路の id など）。判定は判断を外に任せる（判定モデル jev か、外のコマンド）。どちらも何個でも書けて、選ばれるのは「全部を満たすもの」。書く順は結果に関係しない（条件を先に、判定を後にかける）。

`search` は次の順に動く。

1. 「どこを」の選び方で、カタログから当たる販路を選ぶ。選び方が無ければ、全部の販路に当たる。
2. その販路の検索結果の一覧を並列に取る。
3. 「何を」の選び方で、一覧で見かけた売り物のうち、探している物を選ぶ。
4. 選んだものの個別ページを、販路と新品・中古の組ごとに安い順で3件ずつ読む。判定が無ければ、一覧が取れた販路から順に読み始める。
5. 個別ページの値で、条件をもう一度かける。同じ在庫をまとめ、枠（すぐ買える／入札次第／訳あり／中古／いまは買えない）に分ける。

ヤフオクと Yahoo!フリマの検索は、英字と数字の切れ目で語を切り、語ごとに一致を見る。そのため英字で終わる型番（`NA-LX127C`）では、続きのある型番（`NA-LX127CL`・`NA-LX127CR`）が出ない。この2つの販路では、英字を外した語（`NA-LX127`）でも同じように探し、題に `NA-LX127C` を含むものを足す。広げて探したことは、「どこまで探したか」のその販路の行に出る（`取得4件・最安¥135,000（「NA-LX127」でも探し、題に「NA-LX127C」を含むものを足した）`）。

```text
確かめた候補33件：確認済み29・一部4（個別ページを読んだもの。「確認」の列が、そのページを読んだ時刻）
判定	サイト	支払額	税込価格	送料	在庫	状態	販売者	確認	商品名	URL	注記
【中古】23件のうち15件
確認済み	yahoo-shopping	¥15,500	¥15,500	送料無料	在庫あり	傷や汚れあり	エムティーエム	11/21 16:58	良品中古 WH-1000XM5 ブラック …	https://store.shopping.yahoo.co.jp/eco-sty/503763141.html
確認済み	hardoff	¥16,500+送料	¥16,500	送料は配送先しだい	在庫あり	B RANK	ハードオフ伊勢原店	11/21 16:57	SONY ノイズキャンセリングヘッドフォン WH-1000XM5	https://netmall.hardoff.co.jp/product/5323159/	送料：都道府県ごと。MEGURI_PREF を設定すると…
確認済み	iosys	¥20,440	¥19,800	送料¥640	在庫あり	中古Cランク	イオシス	11/21 16:57	WH-1000XM5 ブラック	https://iosys.co.jp/items/audio/earphone_headphone/wh-1000xm5/278921	送料：パソコン・モニタが含まれると別途かかる
…
個別ページを読めなかった候補2件（一覧の値のまま）
理由	サイト	一覧の価格	商品名	URL
ブラウザで開く：価格.com の転送URL（アフィリエイトの中継を通る）なので、取りに行かない	kakaku	¥31,799	WH-1000XM5 (P) [スモーキーピンク]	https://c.kakaku.com/forwarder/…
確かめていない候補256件（一覧の値だけ。探している物と認めたもののうち、販路と新品・中古の組ごとに安い順で3件ずつ読んだ。--read N で増やす）
どこを：カタログの全97販路（--only・--skip・--category・--judge-channel で選ぶ）
何を：一覧で見かけた569件 → --min-price 12000 で141件を外す → --has XM5 で34件を外す → 394件

どこまで探したか：取得18・0件15・読めず32・ブロック9・停止中8・失敗3・ブラウザで開く9・対象外7（サイト×検索語×種類の行数）
kakaku	新 取得95件・最安¥29,998
rakuten	新 取得45件・最安¥1,470 ／ 中古 取得45件・最安¥5,480
yodobashi	新 読めず：ページは取れたが、売り物を読めなかった（HTTP で読めると確かめていない販路。読み方が無いか、一覧をJSで描画している）	https://www.yodobashi.com/?word=WH-1000XM5&…
biccamera	新 ブロック：HTTP 403・題「通信に問題があるためアクセスを遮断しました。」（12/13 20:24）	https://www.biccamera.com/bc/category/?q=WH-1000XM5&sort=02
hands	新 0件
…
```

### 読み方

| 列 | 意味 |
|---|---|
| 判定 | `確認済み`＝個別ページで、名前・税込価格・送料・在庫・販売者・画像・購入の入口の7項目をすべて読めた。`一部（◯◯なし）`＝読んだが、足りない項目がある |
| 支払額 | 税込価格＋送料。`¥16,500+送料` は、送料の額が決まらない（配送先しだい、など）ので、少なくともこの額 |
| 確認 | その個別ページを読んだ時刻 |
| 注記 | 読めなかった項目の理由、値についての但し書き、一覧の値からの変化（`価格 ¥20,500→¥20,000`）、同じ在庫がほかのサイトにもあること |

「どこまで探したか」と「個別ページを読めなかった候補」の理由は、同じ言い方で出る。

| 表示 | 意味 |
|---|---|
| 取得◯件・最安¥… | 検索結果を読めた |
| 0件 | サイトが「該当なし」と返した |
| 読めず：… | 取りに行って、ページは取れたが、売り物を読めなかった。HTTP で読めると確かめていない販路（読み方がまだ無いか、一覧をJSで描画している）。行の右の検索URLをブラウザで開いて見る |
| ブラウザで開く | 取りに行かなかった。検索URLを組み立てられない販路（入り方が出る）か、価格.com の転送URL |
| ブロック：… | 403・429・ボット確認・Access Denied が出た。ブロックと決めた根拠（状態コード・ページの目印）、ページの題、Server ヘッダ、取った時刻が並び、行の右にブロックされたページのURLが出る。そのサイトの、あとの検索は取りに行かない（「同じサイトが、この実行でもうブロックされていたので、取りに行かなかった」と出る） |
| ブロック（日付 に確かめた）：… | 取りに行かなかった。カタログの記録で、どの方法でも読めなかった販路 |
| 停止中 | サイトがメンテナンスや休止中 |
| 対象外 | 買う販路ではない（通販が無い、など） |
| 時間切れ | `--time` の上限までに終わらなかった |
| 失敗 | つながらない、ページが無い（404）、ページの作りが変わった、など |

1回の検索は、何ページか取りに行くことがある（1ページ目、価格.com のショップ一覧のような続きのページ、語を広げた検索）。そのうちの一部がうまくいかなくても、取れた分は残り、うまくいかなかった分は同じ行の（ ）の中に出る。

```
yahuoku	中古 取得3件・最安¥135,000（「NA-LX127」での検索は、ブロック：HTTP 403・Server AkamaiGHost（11/23 20:16））	https://auctions.yahoo.co.jp/…
kakaku	新 取得2件（続きのページは、時間切れ：時間の上限までに終わらなかった。--time で延ばせる）
```

個別ページを読んだあとの送料の問い合わせがうまくいかなかったときは、その候補の注記に出る（`送料の問い合わせは、ブロック：…`）。

## 何を：探している物の選び方

一覧で見かけた売り物のうち、どれを「探している物」と認めるかを書く。どれがいくつ外したかは、出力の「何を：」の行に出る。

| オプション | 認めるもの |
|---|---|
| `--min-price 円` | この額以上のもの（付属品よけ。型番で探すと、安い順の上にイヤーパッドやケースが並ぶ） |
| `--max-price 円` | この額以下のもの |
| `--has 語` | 商品名にこの語を含むもの（大文字小文字・全角半角・空白・ハイフンの違いは無視） |
| `--not 語` | 商品名にこの語を含まないもの |
| `--judge 質問` | 判定モデル jev が「はい」と答えたもの |
| `--judge-cmd コマンド` | 外のコマンドが認めると答えたもの |

```bash
meguri search "WH-1000XM5" --has XM5 --not ケース --min-price 12000 --max-price 60000
```

- 条件（価格・商品名）は一覧の値にかけ、個別ページを読んだあとの値にもう一度かける（一覧と個別ページで価格が違うことがある）。判定は一覧の値に1回だけかける。
- 販路の検索は緩いことがある。ハードオフは WH-1000XM5 の検索に XM4 を返す。`--has XM5` のように、型番の一部で選ぶと外せる。
- 検索語は複数書ける（`meguri search "WH-1000XM5" "4548736132566"`）。価格.com は、JAN で探すと製品ページが出ない（0件になる）ので、型番か商品名も入れる。

### 判定を jev に任せる

「これは探している物か、付属品か」のような判断は、meguri 自身はしない。判定モデル [jev](https://openrouter.ai/docs/guides/community/jev)（TypeSafe の、文章を作らずに確率だけを返すモデル）に、はい／いいえの質問として渡せる。

```bash
export OPENROUTER_API_KEY=…
meguri search "WH-1000XM5" --judge "これは WH-1000XM5 のヘッドホン本体か（ケース・イヤーパッド・ケーブルなどの付属品や、別の型番ではないか）"
```

- 環境変数 `OPENROUTER_API_KEY` が要る。無ければ、何も取りに行かずに、使い方の誤り（終了コード 2）でやめる。キーはログに入れない。
- 売り物1件につき1回、OpenRouter の Decisions API（`POST /api/alpha/decisions`）に聞く。渡すのはその売り物の一覧の値（販路・新品か中古か・検索語・商品名・価格・送料・在庫・販売者・状態・URL）と、質問。配送先は渡さない。
- 「はい」の確率が 0.5 以上なら認める。
- 聞くのは条件を通ったものだけ。`--min-price` などを一緒に書くと、聞く数が減る。同時に聞くのは8本まで。答えはキャッシュしないので、走らせるたびに聞く。
- モデルは `typesafe/jev-1.14`。環境変数 `MEGURI_JEV_MODEL` で変えられる（確率の意味はモデルごとに違う）。
- 1件でも聞けなかったら（通信の失敗、残高不足、jev が答えを断った）、meguri はそこでやめる（終了コード 3）。聞けなかったものを認めたことにも外したことにもしない。

2026-11-21 に、楽天とハードオフの一覧120件で試した。上の質問で70件が外れ、50件（本体）が残った。

### 判定を外のコマンドに任せる

- 売り物が1行に1つの JSON で、コマンドの標準入力に渡る。

  ```json
  {"id":12,"site":"rakuten","market":"new","term":"WH-1000XM5","name":"SONY WH-1000XM5 ケース …","price":1575,"payable":1575,"shipping":"送料無料","stock":null,"seller":"…","condition":null,"url":"https://…"}
  ```

- コマンドは認めるものを1行に1つ標準出力に書く。`id` だけ（`12`）でも、`id` を持つ JSON（入力の行そのままでもよい）でもよい。`"keep": false` を付けた行と、出てこなかった `id` は外れる。
- 終了コードが 0 でなければ、meguri はそこでやめる（判定をかけなかったことにして先へ進まない）。コマンドは5分で打ち切る。

「認める行をそのまま出す」コマンドなら、そのまま判定になる。たとえば jq なら次のとおり。

```bash
meguri search "WH-1000XM5" --min-price 5000 --judge-cmd "jq -c 'select((.name // \"\") | test(\"ケース|カバー|イヤーパッド|互換\") | not)'"
```

## どこを：当たる販路の選び方

当たる販路を、探しに行く前に選ぶ。どれがいくつ外したかは、出力の「どこを：」の行に出る。

| オプション | 当たる販路 |
|---|---|
| `--only id,...` | この id の販路（id は `meguri sites` で分かる。カタログに無い id は、使い方の誤りになる） |
| `--skip id,...` | この id の販路以外 |
| `--category 語,...` | 区分の名前に、どれかの語を含む販路（例：`リユース,フリマ`） |
| `--judge-channel 質問` | 判定モデル jev が「はい」と答えた販路 |
| `--judge-channel-cmd コマンド` | 外のコマンドが当たると答えた販路 |
| `--market new\|used\|all` | 新品・中古・両方（既定は all） |

```bash
meguri search "WH-1000XM5" --category リユース,フリマ --skip jmty --min-price 12000 --has XM5
meguri search "WH-1000XM5" --judge-channel "この店は、ヘッドホンを扱っていそうか"
```

- 1つの `--only` に並べた id は「どれか」。`--only` を2つ書くと「両方に入っているもの」になる。
- 外した販路は当たらないし、「どこまで探したか」にも出ない。外した数は「どこを：」の行に出る。
- 判定には、販路が1行に1つの JSON で渡る。何を探しているかが分かるように、検索語も入る。答え方は「何を」の判定と同じ。

  ```json
  {"id":"mapcamera","name":"マップカメラ","category":"品目別の専門店","sells":["新品","中古"],"reach":"通常のブラウザ要","terms":["WH-1000XM5"]}
  ```

## どこまで：読む数と時間

- `--read N`：販路と新品・中古の組ごとに、安い順で N 件の個別ページを読む（既定は 3）。`--read 0` なら、一覧の値だけを出す。
- `--time 秒`：全体にかける時間の上限（既定は 60）。過ぎたら、読めた分だけで返し、読めなかったものを「時間切れ」として出す。足りなければ `--time` を延ばす。
  - 同じホストへは1本ずつ、2秒おきにしか取りに行かない。応答の遅い販路（楽天の個別ページは1件10秒ほどかかることがある）は、時間内に読み切れないことがある。

## 名指しのページを足す

検索がJSで描画されるサイトの商品は、見つけた個別ページのURLを `--url` で渡すと、同じ結果の中に入る。名指しのページは「どこを」の一部で、「何を」の選び方では外れない。

```bash
meguri search "WH-1000XM5" --min-price 12000 --url "https://lohaco.yahoo.co.jp/store/h-lohaco/item/uu42216/"
```

- 個別ページだけを HTTP で読める販路（コストコ、IKEA、LOHACO など）は、[docs/channels.md の「読めるサイト」](docs/channels.md#読めるサイト)の表にある。カタログに無いサイトのページは、読める項目だけ読んで「一部」にとどめる。
- カタログの段が HTTP でない販路（ヨドバシ、Amazon、メルカリなど）にも、検索URLがあれば取りに行く。段は前に確かめたときの見込みで、結果はその取得で決まる。読み方が無い販路は JSON-LD の一覧だけを読み、読めなければ「読めず」か「ブロック」と出す。

## 出力の形

| `--format` | 中身 |
|---|---|
| `table`（既定） | 上の例の形。タブ区切りで、1件1行。30KB 以内に収める |
| `jsonl` | 1行に1つの JSON。確かめた候補（`meguri.result/2`）、読めなかった候補（`meguri.unread/2`）、集計（`meguri.summary/1`）、どこまで探したか（`meguri.coverage/3`）の順 |
| `md` | 報告用の表。「候補」（確認済み。画像・支払額・在庫と確認時刻・購入のリンク）、「未確認の候補」、「どこまで探したか」 |

`jsonl` の確かめた候補の1行は次のとおり。

```json
{"at":"2026-11-21T16:57:51+09:00","attempts":[{"role":"item","url":"https://netmall.hardoff.co.jp/product/5323159/","at":"2026-11-21T16:57:51+09:00","outcome":"got"}],"buy":{"contents":"カートに入れる","tag":"BuyActive"},"condition":"B RANK","confirmation":{"tag":"Confirmed"},"duplicates":[],"frame":"Secondhand","fromPage":true,"image":"https://…","keys":{"jan":null,"model":"WH-1000XM5","sharedStockId":null,"siteItemId":"2012940000135468"},"name":"SONY ノイズキャンセリングヘッドフォン WH-1000XM5","notes":["送料：都道府県ごと。MEGURI_PREF を設定すると、配送先までの送料を入れる"],"payable":null,"points":null,"priceExcl":15000,"priceIncl":16500,"schema":"meguri.result/2","seller":"ハードオフ伊勢原店","shipping":{"tag":"ByDestination"},"site":"hardoff","stock":{"tag":"InStock"},"url":"https://netmall.hardoff.co.jp/product/5323159/"}
```

```bash
meguri search "WH-1000XM5" --min-price 12000 --has XM5 --format jsonl | jq -r 'select(.schema=="meguri.result/2") | [.payable // .priceIncl, .site, .seller, .at, .url] | @tsv'
```

### 取りに行った結果（attempts）

結果は、した作業と同じ形で出る。失敗は、それが起きたところにだけ書いてある。

| どこに | 何が入るか |
|---|---|
| どこまで探したか（`meguri.coverage/3`）の1行 | 検索1回（販路×語×新品／中古）。`skipped` か `attempts` のどちらかが入る |
| 読めなかった候補（`meguri.unread/2`）の1行 | 個別ページ1つ。`skipped` か `attempts` のどちらかが入る |
| 確かめた候補（`meguri.result/2`）の1行 | 個別ページ1つ。`attempts` に、個別ページと、送料を問い合わせたならその問い合わせが入る |

`skipped` は、取りに行かなかった理由（取りに行ったなら `null`）。`{"why":"needs_browser","reason":"…"}` の形で、`why` は `out_of_scope`（対象外）・`needs_browser`（ブラウザで開く）・`blocked_before`（カタログの記録でブロック。`checked` に確かめた日）・`stopped`（カタログの記録で停止中）。

`attempts` は、取りに行ったページを、した順に並べたもの。1つが1回の取得。

| 項目 | 中身 |
|---|---|
| `role` | 何のために取りに行ったか。`search`（検索の1ページ目）・`follow`（続きのページ）・`wider`（語を広げた検索。`wider` に、広げた語 `term` と、題に含むべき語 `has`）・`item`（個別ページ）・`shipping`（送料の問い合わせ） |
| `url` | 取りに行ったページ（送料の問い合わせは、配送先を残さないよう `?` より前だけ） |
| `at` | 取った時刻 |
| `outcome` | `got`（読めるページが返った）・`not_found`（404）・`blocked`（ブロック）・`host_blocked`（同じサイトがこの実行でもうブロックされていたので、取りに行かなかった）・`stopped`（メンテナンスのページ）・`failed`（つながらない・HTTP 500 など）・`timed_out`（時間切れ） |
| `reason` | `stopped`・`failed` のときの説明 |
| `block` | `blocked`・`host_blocked` のときの、ブロックの事実（下の表） |
| `listed` | 一覧のページが取れたとき、そこから読めたもの。`offers`＝抜き出せた数、`zero`＝サイトが「該当なし」と返した、`kept`＝そのうち結果に残した数 |

どこまで探したかの1行には、`attempts` から計算した状態も入る。`status` は `found`・`zero`・`blocked`・`stopped`・`timed_out`・`failed`・`unreadable` か、`skipped` の `why`。`unreadable`（表では「読めず」）は、HTTP で読めると確かめていない販路に試しに取りに行き（`method` が「HTTP（試し）」）、ページは取れたが売り物を読めなかった検索。`found` は残した数。1件でも残れば `found`、残らず1ページ目が「該当なし」なら `zero`、どちらでもなければ、うまくいかなかった最初の取得で決まる。`found` や `zero` でも、`attempts` の中にうまくいかなかった取得が残っていることがある。

```json
{"schema":"meguri.coverage/3","site":"yahuoku","term":"NA-LX127C","market":"Used","url":"https://auctions.yahoo.co.jp/search/search?p=NA-LX127C&s1=cbids&o1=a","status":"found","found":4,"cheapest":135000,"skipped":null,"attempts":[{"role":"search","url":"https://auctions.yahoo.co.jp/search/search?p=NA-LX127C&s1=cbids&o1=a","at":"2026-11-23T20:18:47+09:00","outcome":"not_found","listed":{"offers":0,"zero":true,"kept":0}},{"role":"wider","wider":{"term":"NA-LX127","has":["NA-LX127C"]},"url":"https://auctions.yahoo.co.jp/search/search?p=NA-LX127&s1=cbids&o1=a","at":"2026-11-23T20:18:49+09:00","outcome":"got","listed":{"offers":10,"zero":false,"kept":4}}],"method":"HTTP","at":"2026-11-23T20:18:47+09:00"}
```

読めなかった候補の1行には、`why`（`skipped` の `why` か、うまくいかなかった最初の取得の `blocked`・`stopped`・`timed_out`・`failed`）と、その説明 `reason` も入る。

ブロックの事実（`block`）の中身は次のとおり。

| 項目 | 中身 |
|---|---|
| `url` | ブロックされたページ |
| `status` | HTTP の状態コード |
| `reason` | ブロックと決めた根拠（`HTTP 403`、`ページに「Access Denied」` など） |
| `title` | ページの題 |
| `server` | 応答の Server ヘッダ（どこの仕組みが止めたかの手がかり） |
| `retryAfter` | 応答の Retry-After ヘッダ |
| `at` | ページを取った時刻 |

走らせるたびに、実行の記録が `~/.cache/meguri/runs/<id>/` に残る（7日で消える。場所は出力の最後の行に出る）。項目ごとの出どころまで入った全項目は `readings.jsonl`（取得の並び `attempts` つき）、一覧で見かけた売り物の全部は `sightings.jsonl`（どのページで見かけたかの `via` つき）、取ったページは `pages/` にある。記録は書くだけで、あとのコマンドが読むことはない。

## 配送先までの送料

```bash
MEGURI_PREF=13 meguri search "WH-1000XM5" --only hardoff --market used --min-price 12000 --has XM5
```

`MEGURI_PREF`（都道府県コード 01〜47 か都道府県名）があると、送料を計算できるサイト（いまはハードオフとトレジャーファクトリー）で、配送先までの送料を問い合わせて、支払額まで出す。配送先は実行の記録に残さない。

## そのほかのコマンド

```bash
meguri item "https://netmall.hardoff.co.jp/product/6531583/"
```

個別ページを1つ読み、項目ごとに「どこから読んだか」をつけて出す。読めなかった項目は `null` で、理由が横に出る。ページを取れなかったら（ブロック・404・停止中 など）、その理由とURLを標準エラーに出し、終了コード3で終わる。ブロックなら、根拠・ページの題・Server ヘッダ・取った時刻が並ぶ。カタログの段が HTTP でない販路のページにも取りに行く（取れなければ、同じく終了コード3）。`--format jsonl`（`meguri.item/2`）には、取得の並び `attempts` が付く。

```bash
meguri sold "WH-1000XM5" --min-price 12000
```

ヤフオクの落札相場。件数・最安・中央値・最高と、落札された出品が出る。`search` の「何を」の選び方（`--min-price`・`--has`・`--judge` など）が使える。

ヤフオクの検索は、英字と数字の切れ目で語を切り、語ごとに一致を見る。そのため英字で終わる型番（`NA-LX127C`）では、続きのある型番（`NA-LX127CL`・`NA-LX127CR`）が出ない。`sold` は、英字を外した語（`NA-LX127`）でも探し（新しい順に100件まで）、題に `NA-LX127C` を含むものを足す。広げて探したことは、表の下の「どこまで探したか」の行に出る。`--format jsonl`（`meguri.sold/2`）の各行には、どのページで見かけたか（`via`）が付く。語を複数並べると、語ごとに探してまとめる（同じ出品は1つにする）。

```bash
meguri recall "ヘッドホン" "headphone"
```

消費者庁と米国 CPSC のリコール情報。CPSC は英語で探すので、英語の語も並べる。題に語が入っているだけのものも混ざるので、対象の型番と期間はリンク先で確かめる。

```bash
MEGURI_PREF=13 meguri ship "https://netmall.hardoff.co.jp/product/6531583/"
```

個別ページを1つ読み、配送先までの送料を入れて出す。

```bash
meguri sites
```

販路の一覧（id・名前・区分・どの方法で読めるか）。`--only` に渡す id はここで分かる。サイトごとの注記は [docs/channels.md](docs/channels.md) にある。

```bash
meguri check --only hardoff,rakuten
```

サイトごとの健康診断。検索を1回、個別ページを1件当てて、いまも読めるかを見る。

どのコマンドにも `--format table|jsonl|md` があり、`--help` でオプションが出る。終了コードは0＝成功（一部のサイトがブロックでも成功）、2＝使い方の誤り、3＝取りに行った全サイトで失敗（か、判定が失敗）。「読めず」は成功に数えない（読み方の無い販路だけを `--only` で選ぶと、3になる）。

## 値の決まり

- 数字は作らない。読めなかった値は `null` にして、理由を書く。税抜しか書いていなければ、税込は `null`（計算しない）。送料が配送先しだいなら、支払額は `null`。
- 値ごとに出どころを持つ。一覧から読んだのか、個別ページのどこ（JSON-LD・本文など）から読んだのかが、`item` の出力と `readings.jsonl` に入る。
- 確認済みは個別ページを読んだものだけ。一覧の値から「確認済み」は作らない。
- ポイントは、ふつうはログインしていない状態の表示（参考）。実際とは違うことがある。`MEGURI_COOKIES` を置くと、ログインした状態の表示を読む。

## ログインした状態で読む

ポイントの倍率のように、ログインした人ごとに変わる値を読みたいときは、自分のブラウザでログインして、Cookie を Netscape の cookies.txt の形で書き出し、そのファイルのパスを `MEGURI_COOKIES` に入れる（`meguri` にも `meguri-web` にも効く）。

```bash
MEGURI_COOKIES=~/.config/meguri/cookies.txt meguri search "WH-1000XM5" --only yahoo-shopping --read 3
```

- meguri はログインしない。パスワードは扱わない。ファイルを読むだけで、書き換えない。
- Cookie は、その Cookie のドメインに合うホストへの取得にだけ付く。ファイルには、使いたいサイトの Cookie だけを入れる（ブラウザの全部の Cookie を書き出したファイルを置くと、ほかのサイトへの取得にも、そのサイトの Cookie が付く）。
- Cookie の値は、出力にも、ログにも、実行の記録にも出さない。Cookie を付けて取ったページは、実行の記録（`pages/`）に置かない。
- Cookie を付けて取ったページのポイントには、注記「Cookie を付けて取った表示」が付く。ログインが切れていても、この注記は付く（ログインできているかは、見分けていない）。Cookie の期限が切れたら、書き出し直す。
- ファイルは、自分だけが読める所に置く（`chmod 600`）。ログインしたのと同じ力を持つ。
- サイトの規約が、機械での取得を禁じていることがある。ログインした状態で当たると、アカウントの側に制限がかかるおそれがある。自分の判断で使う。

## サイトへの当たり方

- Mac の Chrome 136 と同じ User-Agent を名乗る（curl-impersonate が名乗るものと同じ）。403 などが出る販路のうちカタログで決めたものは、Chrome と同じ TLS・HTTP の指紋を持つ curl-impersonate をサブプロセスで動かして取る（実行ファイルは `MEGURI_IMPERSONATE_BIN` → PATH → meguri の実行ファイルと同じ場所の順で選ぶ。nix の包みには同じ bin に含まれている）。
- 同じホストへは同時に1本、間隔は2秒以上。meguri をいくつか同時に走らせても、あわせてこの決まりを守る（`~/.cache/meguri/locks/` のロックファイルで順番を待つ）。取りに行く数は、1つの meguri につき同時に8本まで。
- 取ったページはキャッシュしない。同じ検索をもう一度走らせると、サイトにもう一度当たる。
- 403・429・ボット確認・Access Denied が出たら「ブロック」と記録し、その事実（根拠・ページの題・Server ヘッダ・取った時刻・URL）を結果に入れて、そのサイトのあとの検索はやめる。Chrome の指紋で取る販路では、2秒・4秒・8秒と置いて3回まで取り直す。Akamai の bm-verify の待ちページ（ブラウザの自動確認を待たないと開けない個別ページ）は「停止」として返す。
- 検索結果は1ページ目だけを読む。
- 価格.com の転送URL（アフィリエイトの中継を通るもの）は、自動では開かない。

## 読めるサイト

どの販路を、検索まで読むのか、個別ページだけ読むのか、汎用の抽出だけなのかは、[docs/channels.md の「読めるサイト」](docs/channels.md#読めるサイト)の表にある。この表は手で書かず、カタログとアダプタ、それに実際のサイトに当てた診断（`meguri check --write`）の直近の結果から作る。

表にない販路にも、検索URLがあれば取りに行き、その結果（読めず・ブロック など）を出す。

## 開発

ビルド・テスト・サイトの読み方の足し方・まだ無いものは、[AGENTS.md](AGENTS.md) に書いてある。
