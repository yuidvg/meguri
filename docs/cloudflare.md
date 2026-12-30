# meguri を Cloudflare Workers Free で使う

ブラウザ版の検索エンジンと Web API を TypeScript で実装した。画面は既存の Elm を使う。運用に必要なものは Cloudflare の Workers、SQLite 版 Durable Objects、Workers AI。自宅サーバー、コンテナ、OpenRouter のキー、独自ドメインは不要。

## 初回の設定

1. [Cloudflare ダッシュボード](https://dash.cloudflare.com/) で Workers Free のアカウントを選ぶ。**Workers & Pages → Create application → GitHub** から、GitHub の `yuidvg/meguri` を選ぶ。初回はリポジトリへのアクセスを許可する。
2. 下の設定を入力して **Deploy**。既存の Worker に接続するときは **Settings → Builds → Connect** から同じ設定を使う。
3. デプロイが成功したら、**Workers & Pages → meguri → Settings → Variables and Secrets → Add** で、種類を **Secret**、名前を `MEGURI_PASSWORD` にする。値には半角英数字・記号で16〜128文字、空白なしの専用パスワードを設定し、**Deploy** を押す。推奨はパスワード管理アプリで生成した32文字。ビルド用の変数には入れない。
4. Worker の Overview に表示される HTTPS の `workers.dev` URL を開く。Basic 認証のユーザー名は `meguri`、パスワードは手順3の値。例として「WH-1000XM5 中古 3万円以下」を検索し、終了後に「保存」→「保存した（開く）」で再表示できるか確かめる。この操作では実際に販路へアクセスする。

| Workers Builds の項目 | 値 |
|---|---|
| Worker name | `meguri` |
| Production branch / Git branch | `cloudflare-free` |
| Root directory | `/`（リポジトリのルート） |
| Build command | `npm run build && npm test` |
| Deploy command | `npx wrangler deploy` |
| 非本番ブランチのビルド | オフを推奨 |

[Git 連携](https://developers.cloudflare.com/workers/ci-cd/builds/)と[ビルド設定](https://developers.cloudflare.com/workers/ci-cd/builds/configuration/)に従い、対象ブランチへの push で再デプロイされる。Node.js は `.node-version` で 24 を指定している。静的ファイル、AI のバインディングと SQLite 用の初回マイグレーションは [wrangler.jsonc](../wrangler.jsonc) にある。D1 や KV の手動作成は不要。

- 503 でパスワード設定を求められた場合は、[Worker の実行時 Secret](https://developers.cloudflare.com/workers/configuration/secrets/) の名前・文字数・空白を確認する。未設定の間は API も画面も使えない。
- 401 が続く場合は、ブラウザが以前の認証情報を保持していないかプライベートウィンドウで確かめる。
- この構成は個人用。パスワードを知る人は全員、同じ保存結果を読んだり削除したりできる。パスワードを Git に置かない。

## 無料枠と検索範囲

- [Workers Free](https://developers.cloudflare.com/workers/platform/limits/) は1日10万リクエスト。[Durable Objects Free](https://developers.cloudflare.com/durable-objects/platform/pricing/) は別枠で1日10万リクエスト、13,000 GB秒などの上限がある。1回の検索で複数の販路に問い合わせるため、検索回数とは一致しない。Free で枠を使い切ると、該当の処理が失敗することがある。既に Paid のアカウントでは無料枠超過分に課金され得る。
- [Workers AI](https://developers.cloudflare.com/workers-ai/platform/pricing/) の無料枠は1日10,000 Neurons。検索文の解釈と候補の比較に使う。検索文と、比較対象の最大40件の商品名・価格・状態などがモデルに渡る。AI が利用できない場合も、語と明示された新品・中古・価格条件で検索できる。結論は表示しない。
- 販路は [Catalog.hs](../engine/src/Meguri/Catalog.hs) を共有する。検索 URL がある販路へ Workers の fetch でアクセスする。検索語は販売サイトに送られ、商品画像やアイコンは利用者のブラウザから取得する。サイト側の制限により、手元で読めたサイトでも Cloudflare からは開けない場合がある。Cookie ファイル、curl-impersonate、プロキシ、都道府県を指定した送料の問い合わせは使わない。転送先は自動でたどらない。
- 同一ホストへのアクセスは1本ずつ、取得終了から次の取得まで2秒以上空ける。1ページ4 MiB・12秒、全体60秒を目安とし、一覧のあと販路と新品・中古の組ごとに安い順に最大3件を再確認する。ブロックや時間切れはほかの結果と分けて返す。
- 空箱・交換用部品などの除外には商品名の語を使う。jev による同一機種・容量の判定は行わない。チェックを外すとこの除外を止められる。
- 保存ボタンを押した結果だけを SQLite に保存する。1回4 MiB、3,000候補、全体で500件・900 MiBまで。過去の検索結果を新しい検索のキャッシュには使わない。手元の Haskell 版の保存フォルダとは独立している。

## 開発と検証

リポジトリのルートで実行する。

```sh
npm ci
npm run build
npm test
npx wrangler deploy --dry-run
```

- `cloudflare/worker.ts` は認証と静的配信を受け持ち、検索や保存をまとめる `Meguri` と、ホストごとの取得・解析を受け持つ `Site` を Durable Objects として定義する。初回のビルドでは Elm の依存関係も取得する。配信するファイルは `cloudflare/build.mjs` で指定した4つだけ。
- `npm test` は販売サイトや実際の AI を呼ばない。既存のエンジン用の入力例と期待値から、Web に関係する一覧・個別ページをすべて照合する。商品名、価格、送料、在庫、入札、画像、購入の入口、確認済みかなどが対象。CLI 専用のリコールや各値の取得元の詳細は含まない。Miniflare では認証、途中結果、保存・削除まで実行する。
- 販路を変えるときは `engine/src/Meguri/Catalog.hs` を編集し、従来のカタログ更新に加えて `nix run .#codegen` で `web/frontend/src/Api/channels.json` を再生成する。生成ファイルは直接編集しない。Nix の `checks.codegen` が差分を検出する。
- 手元で試すには Git 管理外の `.dev.vars` に `MEGURI_PASSWORD` を設定して `npm run dev`。実際に検索すると販売サイトに接続し、Workers AI を使う場合はアカウントの枠を消費する。
